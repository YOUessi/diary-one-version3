import Foundation

struct EvidenceBuildProgress: Equatable, Sendable {
    static let idle = EvidenceBuildProgress(completedAssets: 0, totalAssets: 0, phase: "")

    let completedAssets: Int
    let totalAssets: Int
    let phase: String

    var fraction: Double {
        guard totalAssets > 0 else { return 0 }
        return min(max(Double(completedAssets) / Double(totalAssets), 0), 1)
    }
}

struct AppLibraryEvidenceBundle: Sendable {
    let id: UUID
    let day: LocalDay
    let createdAt: Date
    let directory: URL
    let manifestURL: URL
    let manifest: AppLibraryBundleManifest

    var rawAssetIDs: [UUID] {
        manifest.assets.compactMap { UUID(uuidString: $0.assetID) }
    }
}

struct AppLibraryBundleManifest: Codable, Sendable {
    static let version = "DIARY_ONE_APP_LIBRARY_BUNDLE_V02"
    static let historicalVersionV01 = "DIARY_ONE_APP_LIBRARY_BUNDLE_V01"

    let bundleVersion: String
    let researchOnly: Bool
    let session: Session
    let device: Device
    let normalization: Normalization
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case bundleVersion = "bundle_version"
        case researchOnly = "research_only"
        case session
        case device
        case normalization
        case assets
    }

    struct Session: Codable, Sendable {
        let sessionID: String
        let exportedAt: String
        let timezone: String
        let localDay: String

        enum CodingKeys: String, CodingKey {
            case sessionID = "session_id"
            case exportedAt = "exported_at"
            case timezone
            case localDay = "local_day"
        }
    }

    struct Device: Codable, Sendable {
        let deviceID: String
        let hardwareRevision: String
        let firmwareVersion: String
        let sdkVersion: String

        enum CodingKeys: String, CodingKey {
            case deviceID = "device_id"
            case hardwareRevision = "hardware_revision"
            case firmwareVersion = "firmware_version"
            case sdkVersion = "sdk_version"
        }
    }

    struct Normalization: Codable, Sendable {
        let width: Int
        let height: Int
        let orientation: String
        let aspectRatio: String
        let spatialTransform: String
        let temporalTransform: String
        let canonicalFrameOffsetsMS: [Int]
        let evidenceProfileVersion: String?
        let jpegQuality: Double?
        let pipelineVersion: String?

        enum CodingKeys: String, CodingKey {
            case width
            case height
            case orientation
            case aspectRatio = "aspect_ratio"
            case spatialTransform = "spatial_transform"
            case temporalTransform = "temporal_transform"
            case canonicalFrameOffsetsMS = "canonical_frame_offsets_ms"
            case evidenceProfileVersion = "evidence_profile_version"
            case jpegQuality = "jpeg_quality"
            case pipelineVersion = "pipeline_version"
        }
    }

    struct Asset: Codable, Sendable {
        let assetID: String
        let mediaKind: String
        let mediaSource: String?
        let originalFileExtension: String?
        let captureTime: String
        let timelineOffsetMS: Int
        let originalSHA256: String
        let originalBytes: Int64
        let originalWidth: Int
        let originalHeight: Int
        let originalDurationMS: Int?
        let logicalAssetDurationMS: Int
        let materializedVideo: Bool
        let originalIncluded: Bool
        let source: String
        let captureTimeTrust: String
        let evidenceSamplingProfile: String?
        let evidenceWindowCount: Int?
        let frames: [Frame]

        enum CodingKeys: String, CodingKey {
            case assetID = "asset_id"
            case mediaKind = "media_kind"
            case mediaSource = "media_source"
            case originalFileExtension = "original_file_extension"
            case captureTime = "capture_time"
            case timelineOffsetMS = "timeline_offset_ms"
            case originalSHA256 = "original_sha256"
            case originalBytes = "original_bytes"
            case originalWidth = "original_width"
            case originalHeight = "original_height"
            case originalDurationMS = "original_duration_ms"
            case logicalAssetDurationMS = "logical_asset_duration_ms"
            case materializedVideo = "materialized_video"
            case originalIncluded = "original_included"
            case source
            case captureTimeTrust = "capture_time_trust"
            case evidenceSamplingProfile = "evidence_sampling_profile"
            case evidenceWindowCount = "evidence_window_count"
            case frames
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(assetID, forKey: .assetID)
            try container.encode(mediaKind, forKey: .mediaKind)
            try container.encodeIfPresent(mediaSource, forKey: .mediaSource)
            try container.encodeIfPresent(originalFileExtension, forKey: .originalFileExtension)
            try container.encode(captureTime, forKey: .captureTime)
            try container.encode(timelineOffsetMS, forKey: .timelineOffsetMS)
            try container.encode(originalSHA256, forKey: .originalSHA256)
            try container.encode(originalBytes, forKey: .originalBytes)
            try container.encode(originalWidth, forKey: .originalWidth)
            try container.encode(originalHeight, forKey: .originalHeight)
            if let originalDurationMS {
                try container.encode(originalDurationMS, forKey: .originalDurationMS)
            } else {
                try container.encodeNil(forKey: .originalDurationMS)
            }
            try container.encode(logicalAssetDurationMS, forKey: .logicalAssetDurationMS)
            try container.encode(materializedVideo, forKey: .materializedVideo)
            try container.encode(originalIncluded, forKey: .originalIncluded)
            try container.encode(source, forKey: .source)
            try container.encode(captureTimeTrust, forKey: .captureTimeTrust)
            try container.encodeIfPresent(evidenceSamplingProfile, forKey: .evidenceSamplingProfile)
            try container.encodeIfPresent(evidenceWindowCount, forKey: .evidenceWindowCount)
            try container.encode(frames, forKey: .frames)
        }
    }

    struct Frame: Codable, Sendable {
        let frameID: String
        let windowIndex: Int?
        let windowCount: Int?
        let sampleRole: String?
        let canonicalOffsetMS: Int
        let sourceTimestampMS: Int?
        let relativePath: String
        let sha256: String
        let width: Int
        let height: Int
        let spatialTransform: String
        let byteCount: Int64

        enum CodingKeys: String, CodingKey {
            case frameID = "frame_id"
            case windowIndex = "window_index"
            case windowCount = "window_count"
            case sampleRole = "sample_role"
            case canonicalOffsetMS = "canonical_offset_ms"
            case sourceTimestampMS = "source_timestamp_ms"
            case relativePath = "relative_path"
            case sha256
            case width
            case height
            case spatialTransform = "spatial_transform"
            case byteCount = "byte_count"
        }

        init(
            frameID: String,
            windowIndex: Int?,
            windowCount: Int?,
            sampleRole: String?,
            canonicalOffsetMS: Int,
            sourceTimestampMS: Int?,
            relativePath: String,
            sha256: String,
            width: Int,
            height: Int,
            spatialTransform: String,
            byteCount: Int64
        ) {
            self.frameID = frameID
            self.windowIndex = windowIndex
            self.windowCount = windowCount
            self.sampleRole = sampleRole
            self.canonicalOffsetMS = canonicalOffsetMS
            self.sourceTimestampMS = sourceTimestampMS
            self.relativePath = relativePath
            self.sha256 = sha256
            self.width = width
            self.height = height
            self.spatialTransform = spatialTransform
            self.byteCount = byteCount
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            frameID = try container.decode(String.self, forKey: .frameID)
            windowIndex = try container.decodeIfPresent(Int.self, forKey: .windowIndex)
            windowCount = try container.decodeIfPresent(Int.self, forKey: .windowCount)
            sampleRole = try container.decodeIfPresent(String.self, forKey: .sampleRole)
            canonicalOffsetMS = try container.decode(Int.self, forKey: .canonicalOffsetMS)
            sourceTimestampMS = try container.decodeIfPresent(Int.self, forKey: .sourceTimestampMS)
            relativePath = try container.decode(String.self, forKey: .relativePath)
            sha256 = try container.decode(String.self, forKey: .sha256)
            width = try container.decode(Int.self, forKey: .width)
            height = try container.decode(Int.self, forKey: .height)
            spatialTransform = try container.decode(String.self, forKey: .spatialTransform)
            byteCount = try container.decodeIfPresent(Int64.self, forKey: .byteCount) ?? 0
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(frameID, forKey: .frameID)
            try container.encodeIfPresent(windowIndex, forKey: .windowIndex)
            try container.encodeIfPresent(windowCount, forKey: .windowCount)
            try container.encodeIfPresent(sampleRole, forKey: .sampleRole)
            try container.encode(canonicalOffsetMS, forKey: .canonicalOffsetMS)
            if let sourceTimestampMS {
                try container.encode(sourceTimestampMS, forKey: .sourceTimestampMS)
            } else {
                // The frozen bundle contract requires this key to exist as JSON null for photos.
                try container.encodeNil(forKey: .sourceTimestampMS)
            }
            try container.encode(relativePath, forKey: .relativePath)
            try container.encode(sha256, forKey: .sha256)
            try container.encode(width, forKey: .width)
            try container.encode(height, forKey: .height)
            try container.encode(spatialTransform, forKey: .spatialTransform)
            // byteCount is an App-side integrity/size value. It is intentionally
            // omitted because the strict V02 wire schema does not declare it.
        }
    }
}
