import Foundation

struct V4PreparedUpload: Codable, Sendable {
    struct Part: Codable, Sendable { let name: String; let filename: String?; let mime: String; let data: Data }
    let revisionID: String
    let sessionID: String
    let manifestSHA256: String
    let createdAt: Date
    let day: String
    let scope: String
    let assets: [RawAsset]
    let mediaURLs: [String: URL]
    let frameTimesMS: [String: Int]
    let parts: [Part]
    // nil is a legacy envelope: conservatively assume it may have reached BFF.
    // Only explicitly false drafts may be discarded after a newer import.
    var submissionAttempted: Bool? = nil
    var submissionEditor: V4ChapterEditor? = nil
    func directInput() throws -> (durations: [String: Int], frames: [String: V4SavedRevision.SubmittedFrame]) {
        struct Manifest: Decodable {
            struct Frame: Decodable { let frame_id: String; let sha256: String }
            struct Asset: Decodable {
                let asset_id: String
                let media_kind: String
                let original_duration_ms: Int?
                let frames: [Frame]
            }
            let assets: [Asset]
        }
        guard let part = parts.first(where: { $0.name == "manifest" }),
              PinnedResearchSchema.digest(part.data) == manifestSHA256 else { throw V4IntegrationError.invalidResponse }
        let manifest = try JSONDecoder().decode(Manifest.self, from: part.data)
        var durations: [String: Int] = [:]
        var frames: [String: V4SavedRevision.SubmittedFrame] = [:]
        for asset in manifest.assets {
            if asset.media_kind == "VIDEO", let duration = asset.original_duration_ms, duration > 0 {
                durations[asset.asset_id] = duration
            }
            for (index, frame) in asset.frames.enumerated() {
                guard frames[frame.frame_id] == nil else { throw V4IntegrationError.invalidResponse }
                frames[frame.frame_id] = .init(sourceID: asset.asset_id, index: index, sha256: frame.sha256)
            }
        }
        return (durations, frames)
    }

    var multipart: [V4MultipartPart] { parts.map { .init(name: $0.name, filename: $0.filename, mime: $0.mime, data: $0.data) } }
}

actor V4EvidenceBuilder {
    let model: V4MobileCLIP
    private let featureCache: V4FeatureCache?
    init(model: V4MobileCLIP, featureCache: V4FeatureCache? = nil) {
        self.model = model; self.featureCache = featureCache
    }
    func prepare(assets: [RawAsset], store: FileRawAssetStore, scope: String,
                 revisionID: String = UUID().uuidString.lowercased(), sessionID: String = UUID().uuidString.lowercased(),
                 editor: V4ChapterEditor = .product) async throws -> V4PreparedUpload {
        try V4UploadCapacity.validate(assets, editor: editor)
        guard !assets.isEmpty, assets.count <= V4UploadCapacity.maxAssets, Set(assets.map(\.localDay)).count == 1,
              Set(assets.map(\.id)).count == assets.count else { throw V4IntegrationError.resourceLimit }
        guard UUID(uuidString: revisionID) != nil, UUID(uuidString: sessionID) != nil else { throw V4IntegrationError.invalidResponse }
        let revision = revisionID, session = sessionID
        var manifestAssets: [[String: Any]] = [], featureRows: [[String: Any]] = []
        var parts: [V4PreparedUpload.Part] = [], mediaURLs: [String: URL] = [:], frameTimesMS: [String: Int] = [:], bytes = 0, windowCount = 0
        let current = try await store.snapshot()
        guard Set(current.assets.map(\.id)).count == current.assets.count else { throw V4IntegrationError.invalidResponse }
        let registered = Dictionary(uniqueKeysWithValues: current.assets.map { ($0.id, $0) })
        for (index, asset) in assets.enumerated() {
            try Task.checkCancellation()
            guard asset.fileSizeBytes > 0, asset.fileSizeBytes <= 512 * 1_024 * 1_024 else { throw V4IntegrationError.resourceLimit }
            guard registered[asset.id] == asset else { throw V4IntegrationError.invalidLocalMedia }
            let source = try await store.mediaURL(for: asset)
            guard source.isFileURL else { throw V4IntegrationError.invalidLocalMedia }
            // Revalidate the original hash before feature extraction; a changed
            // local file must not inherit another source's evidence identity.
            let original: Data
            do { original = try Data(contentsOf: source, options: .mappedIfSafe) }
            catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileReadCorruptFile {
                throw V4IntegrationError.invalidLocalMedia
            }
            guard Int64(original.count) == asset.fileSizeBytes, PinnedResearchSchema.digest(original) == asset.contentSHA256 else { throw V4IntegrationError.invalidLocalMedia }
            let rendered: ResearchRenderedAsset
            do { rendered = try await ResearchEvidenceRenderer.render(source, kind: asset.kind, revision: .r2) }
            catch ResearchAdmissionError.invalid(_) { throw V4IntegrationError.invalidLocalMedia }
            windowCount += rendered.frames.first?.sample.windowCount ?? 0
            guard featureRows.count + rendered.frames.count <= editor.maxFrames,
                  windowCount <= V4UploadCapacity.maxWindows else { throw V4IntegrationError.resourceLimit }
            let id = asset.id.uuidString.lowercased(), aid = "asset_" + id
            mediaURLs[id] = source
            var frames: [[String: Any]] = []
            for (frameIndex, frame) in rendered.frames.enumerated() {
                let fid = "frame_\(id)_" + String(format: "%02d", frameIndex)
                let path = Self.evidencePath(assetID: aid, frameIndex: frameIndex)
                let hash = PinnedResearchSchema.digest(frame.jpeg)
                if let timestamp = frame.timestampMS { frameTimesMS[fid] = timestamp }
                bytes += frame.jpeg.count
                guard bytes <= editor.maxEvidenceBytes else { throw V4IntegrationError.resourceLimit }
                let vector: [Float]
                if let featureCache {
                    let model = model
                    vector = try await featureCache.embedding(jpeg: frame.jpeg) { try await model.embedding(jpeg: $0) }
                } else { vector = try await model.embedding(jpeg: frame.jpeg) }
                featureRows.append(["asset_id": aid, "frame_id": fid, "evidence_sha256": hash,
                    "embedding_source": asset.kind == .photo ? "NORMALIZED_PHOTO" : "DECODED_PROBE", "input_sha256": hash, "vector": vector])
                frames.append(["frame_id": fid, "window_index": frame.sample.windowIndex,
                    "window_count": frame.sample.windowCount, "sample_role": frame.sample.sampleRole,
                    "canonical_offset_ms": frame.sample.canonicalOffsetMS,
                    "source_timestamp_ms": frame.timestampMS.map { $0 as Any } ?? NSNull(),
                    "relative_path": path, "sha256": hash, "width": 768, "height": 1024,
                    "spatial_transform": "ASPECT_FIT_LETTERBOX"])
                parts.append(.init(name: fid, filename: fid + ".jpg", mime: "image/jpeg", data: frame.jpeg))
            }
            let windows = rendered.frames[0].sample.windowCount
            // Preserve the source's declared datum, never infer it from today's
            // phone location or silently assume unknown accuracy is zero.
            var location: Any = NSNull()
            if let gps = asset.location {
                location = ["latitude": gps.latitude, "longitude": gps.longitude,
                    "accuracy_m": gps.horizontalAccuracyMeters.map { $0 as Any } ?? NSNull(),
                    "source": gps.source == .photoLibraryAsset ? "PHOTOS" : "EMBEDDED",
                    "coordinate_system": gps.coordinateSystem == "WGS84" ? "WGS84" : "UNKNOWN"] as [String: Any]
            }
            let metadata: [String: Any] = [
                "captured_at_utc": asset.captureTimeTrust == .importFallback || ![CaptureTimeZoneSource.embeddedOffset, .locationDerived].contains(asset.captureTimeZoneSource ?? .unavailable) ? NSNull() : ISO8601DateFormatter().string(from: asset.capturedAt) as Any,
                "time_source": asset.captureTimeTrust == .photoLibraryAsset ? "PHOTOS" : asset.captureTimeTrust == .embeddedMetadata ? "EMBEDDED" : "UNKNOWN",
                "capture_origin": asset.source == .diaryOneManual ? "MANUAL" : asset.source == .diaryOneAuto ? "AUTOMATIC" : "UNKNOWN",
                "import_source": asset.source == .photoLibraryTest ? "PHOTO_LIBRARY" : asset.source == .localFileTest ? "LOCAL_FILE" : "WEARABLE",
                "location": location]
            manifestAssets.append(["asset_id": aid, "media_kind": asset.kind.rawValue,
                "media_source": "PHONE_LIBRARY_DAY_TEST", "original_file_extension": source.pathExtension.lowercased(),
                "original_sha256": asset.contentSHA256, "original_bytes": asset.fileSizeBytes,
                "original_width": rendered.width, "original_height": rendered.height,
                "original_duration_ms": rendered.durationMS.map { $0 as Any } ?? NSNull(),
                "original_included": false, "sequence_index": index, "logical_asset_duration_ms": 9000,
                "materialized_video": false, "evidence_window_count": windows,
                "evidence_sampling_profile": asset.kind == .photo ? "PHOTO_SINGLE_FRAME" : windows == 1 ? "VIDEO_SINGLE_WINDOW_THREE" : "VIDEO_MULTI_WINDOW_TWO_PER_WINDOW",
                "frames": frames, "capture_metadata": metadata])
        }
        let manifest: [String: Any] = ["bundle_version": "DIARY_ONE_APP_LIBRARY_BUNDLE_V04", "research_only": true,
            "session": ["session_id": session, "exported_at": ISO8601DateFormatter().string(from: Date()), "timezone": "TEST_DAY_NO_TIMEZONE"],
            "device": ["device_id": "native-local-import", "hardware_revision": "IPHONE_PHOTO_LIBRARY", "firmware_version": "NOT_APPLICABLE", "sdk_version": "ios-v4-native-integration-v1"],
            "normalization": ["width": 768, "height": 1024, "orientation": "PORTRAIT", "aspect_ratio": "3:4", "spatial_transform": "ASPECT_FIT_LETTERBOX", "temporal_transform": "PHONE_TEST_DURATION_WINDOWS_V01", "evidence_profile_version": "PHONE_TEST_DURATION_WINDOWS_V01", "canonical_frame_offsets_ms": [1500,4500,7500]],
            "assets": manifestAssets]
        let data = try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys, .withoutEscapingSlashes])
        let features: [String: Any] = ["schema_version": "DIARY_ONE_MOBILECLIP_FEATURES_V1",
            "manifest_sha256": PinnedResearchSchema.digest(data),
            "space": ["model_sha256": V4MobileCLIP.modelHash, "preprocessing": V4FeatureCache.preprocessing, "dimension": 512], "frames": featureRows]
        let featureData = try JSONSerialization.data(withJSONObject: features, options: [.sortedKeys])
        guard featureData.count <= V4UploadCapacity.maxFeatureBytes, data.count <= 4 * 1_024 * 1_024 else { throw V4IntegrationError.resourceLimit }
        parts += [.init(name: "manifest", filename: "bundle.json", mime: "application/json", data: data),
                  .init(name: "mobileclip_features", filename: "mobileclip_features.json", mime: "application/json", data: featureData),
                  .init(name: "day_revision_id", filename: nil, mime: "text/plain", data: Data(revision.utf8))]
        // Leave room for multipart headers inside the unchanged 128 MiB wire limit.
        guard parts.reduce(0, { $0 + $1.data.count }) <= 124 * 1_024 * 1_024 else { throw V4IntegrationError.resourceLimit }
        return .init(revisionID: revision, sessionID: session, manifestSHA256: PinnedResearchSchema.digest(data), createdAt: Date(), day: assets[0].localDay.rawValue, scope: scope, assets: assets, mediaURLs: mediaURLs, frameTimesMS: frameTimesMS, parts: parts, submissionAttempted: false)
    }

    nonisolated static func evidencePath(assetID: String, frameIndex: Int) -> String {
        "frames/\(assetID)_" + String(format: "frame_%02d.jpg", frameIndex)
    }
}
