import Foundation

/// Internal safeguards, not a product limit or a grant of cloud permission.
struct ResearchEvidenceBudget: Codable, Equatable, Sendable {
    var maxAssets = 200
    var maxOriginalBytes = 512 * 1_024 * 1_024
    var maxFrames = 1_200
    var maxPayloadBytes = 64 * 1_024 * 1_024

    func validate() throws {
        guard maxAssets > 0, maxOriginalBytes > 0, maxFrames > 0,
              maxPayloadBytes > 0, maxPayloadBytes <= 256 * 1_024 * 1_024 else {
            throw ResearchAdmissionError.invalid("research resource budget")
        }
    }
}

struct ResearchEvidencePart: Sendable {
    let relativePath: String
    let data: Data
    fileprivate init(relativePath: String, data: Data) { self.relativePath = relativePath; self.data = data }
}

/// Future transport must consume these exact checked bytes, not reopen paths or zip a directory.
/// This is technical readiness only; it contains no destination or cloud authorization.
struct ResearchEvidencePayload: Sendable {
    let request: ResearchRequestSnapshot
    let parts: [ResearchEvidencePart]
    var totalBytes: Int { parts.reduce(0) { $0 + $1.data.count } }
    fileprivate init(request: ResearchRequestSnapshot, parts: [ResearchEvidencePart]) { self.request = request; self.parts = parts }
}

struct ResearchEvidencePackage: Sendable {
    let directory: URL
    let request: ResearchRequestSnapshot
    fileprivate let sources: [RawAsset]
    fileprivate let budget: ResearchEvidenceBudget
    var selectedRawAssetIDs: [UUID] { sources.map(\.id) }

    fileprivate init(directory: URL, request: ResearchRequestSnapshot, sources: [RawAsset], budget: ResearchEvidenceBudget) {
        self.directory = directory; self.request = request; self.sources = sources; self.budget = budget
    }

    /// Metadata for exact rediscovery, not another source of upload permission.
    func receiptSnapshot() throws -> ResearchEvidenceReceipt {
        guard let packageID = UUID(uuidString: directory.lastPathComponent),
              directory.lastPathComponent == packageID.uuidString else {
            throw ResearchAdmissionError.invalid("committed package directory identity")
        }
        let receipt = ResearchEvidenceReceipt(schemaVersion: 1, revision: request.revision,
            packageID: packageID, sessionID: request.sessionID, manifestSHA256: request.manifestSHA256,
            manifestByteCount: request.manifestData.count, sourceSnapshots: sources, budget: budget)
        try receipt.validate(manifestData: request.manifestData)
        return receipt
    }

    /// Reopens the existing package only after full byte, schema and source
    /// binding checks. The private payload initializer remains inaccessible.
    static func reopen(directory: URL, receipt: ResearchEvidenceReceipt) throws -> Self {
        try receipt.validate()
        guard directory.lastPathComponent == receipt.packageID.uuidString else {
            throw ResearchAdmissionError.invalid("receipt package directory identity")
        }
        let data = try ResearchEvidenceIO.read(root: directory, relativePath: "bundle.json", limit: 2 * 1_024 * 1_024)
        try receipt.validate(manifestData: data)
        let request = try X02V041ResearchAdapter(revision: receipt.revision).prepareRequest(manifestData: data,
            expectedRawAssetIDs: Set(receipt.selectedRawAssetIDs))
        _ = try readPayload(directory: directory, expected: request, budget: receipt.budget)
        return .init(directory: directory, request: request, sources: receipt.sourceSnapshots, budget: receipt.budget)
    }

    /// Revalidates current library membership and every byte. Does not itself send anything.
    func checkedPayload(selectedIDs: [UUID], store: FileRawAssetStore) async throws -> ResearchEvidencePayload {
        guard selectedIDs == sources.map(\.id) else { throw ResearchAdmissionError.invalid("selection changed") }
        let current = try await store.snapshot()
        for asset in sources {
            guard current.assets.filter({ $0.id == asset.id }) == [asset] else {
                throw ResearchAdmissionError.invalid("imported source changed or was removed")
            }
        }
        return try Self.readPayload(directory: directory, expected: request, budget: budget)
    }

    fileprivate static func readPayload(directory: URL, expected: ResearchRequestSnapshot,
                                        budget: ResearchEvidenceBudget) throws -> ResearchEvidencePayload {
        try budget.validate()
        let manifest = try ResearchEvidenceIO.read(root: directory, relativePath: "bundle.json", limit: 2 * 1_024 * 1_024)
        guard manifest == expected.manifestData else { throw ResearchAdmissionError.invalid("package manifest changed") }
        let adapter = try X02V041ResearchAdapter(revision: expected.revision)
        let request = try adapter.prepareRequest(manifestData: manifest, expectedRawAssetIDs: expected.rawAssetIDs)
        let json = try JSONDecoder().decode(ResearchJSONValue.self, from: manifest)
        let assets = try json.list("assets")
        guard assets.count <= budget.maxAssets else { throw ResearchAdmissionError.invalid("asset budget") }
        let frames = try assets.flatMap { try $0.list("frames") }
        guard frames.count <= budget.maxFrames else { throw ResearchAdmissionError.invalid("frame budget") }
        let paths = try frames.map { try $0.text("relative_path") }
        guard !paths.contains("bundle.json") else { throw ResearchAdmissionError.invalid("reserved manifest path") }
        try ResearchEvidenceIO.exactInventory(root: directory, files: Set(paths + ["bundle.json"]))
        var parts = [ResearchEvidencePart(relativePath: "bundle.json", data: manifest)], count = manifest.count
        guard count <= budget.maxPayloadBytes else { throw ResearchAdmissionError.invalid("payload budget") }
        for frame in frames {
            try Task.checkCancellation()
            let path = try frame.text("relative_path")
            let data = try ResearchEvidenceIO.read(root: directory, relativePath: path,
                limit: min(4 * 1_024 * 1_024, budget.maxPayloadBytes - count))
            try adapter.verifyFrameBytes(data, frameID: frame.text("frame_id"), request: request)
            try ResearchEvidenceRenderer.validateJPEG(data)
            count += data.count
            parts.append(.init(relativePath: path, data: data))
        }
        return .init(request: request, parts: parts)
    }
}

/// Local metadata only: no absolute paths, image bytes, credentials or authority
/// to send. Original capture metadata is retained as-is, never inferred here.
struct ResearchEvidenceReceipt: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let revision: ResearchAlgorithmRevision
    let packageID: UUID
    let sessionID: String
    let manifestSHA256: String
    let manifestByteCount: Int
    let sourceSnapshots: [RawAsset]
    let budget: ResearchEvidenceBudget
    var selectedRawAssetIDs: [UUID] { sourceSnapshots.map(\.id) }

    fileprivate init(schemaVersion: Int, revision: ResearchAlgorithmRevision, packageID: UUID,
                     sessionID: String, manifestSHA256: String, manifestByteCount: Int,
                     sourceSnapshots: [RawAsset], budget: ResearchEvidenceBudget) {
        self.schemaVersion = schemaVersion; self.revision = revision; self.packageID = packageID
        self.sessionID = sessionID; self.manifestSHA256 = manifestSHA256; self.manifestByteCount = manifestByteCount
        self.sourceSnapshots = sourceSnapshots; self.budget = budget
    }

    func validate() throws {
        try budget.validate()
        try JobServiceValidation.hash(manifestSHA256)
        guard schemaVersion == 1, UUID(uuidString: sessionID) == packageID,
              sessionID == packageID.uuidString.lowercased(),
              manifestByteCount > 0, manifestByteCount <= 2 * 1_024 * 1_024,
              manifestByteCount <= budget.maxPayloadBytes,
              !sourceSnapshots.isEmpty, sourceSnapshots.count <= budget.maxAssets,
              Set(selectedRawAssetIDs).count == sourceSnapshots.count else {
            throw ResearchAdmissionError.invalid("evidence receipt identity or budget")
        }
        for asset in sourceSnapshots {
            _ = try ResearchEvidenceIO.components(asset.relativeMediaPath)
            try JobServiceValidation.hash(asset.contentSHA256)
            guard asset.source == .photoLibraryTest, asset.fileSizeBytes > 0,
                  asset.fileSizeBytes <= budget.maxOriginalBytes,
                  asset.importedAt.timeIntervalSinceReferenceDate.isFinite,
                  asset.capturedAt.timeIntervalSinceReferenceDate.isFinite else {
                throw ResearchAdmissionError.invalid("evidence receipt source snapshot")
            }
        }
    }

    func validate(manifestData: Data) throws {
        try validate()
        guard manifestData.count == manifestByteCount,
              PinnedResearchSchema.digest(manifestData) == manifestSHA256 else {
            throw ResearchAdmissionError.invalid("receipt original manifest bytes")
        }
        let request = try X02V041ResearchAdapter(revision: revision).prepareRequest(manifestData: manifestData,
            expectedRawAssetIDs: Set(selectedRawAssetIDs))
        guard request.sessionID == sessionID else { throw ResearchAdmissionError.invalid("receipt session binding") }
        let manifest = try JSONDecoder().decode(ResearchJSONValue.self, from: manifestData)
        let assets = try manifest.list("assets")
        guard assets.count == sourceSnapshots.count else { throw ResearchAdmissionError.invalid("receipt source inventory") }
        for (asset, snapshot) in zip(assets, sourceSnapshots) {
            let ext = URL(fileURLWithPath: snapshot.relativeMediaPath).pathExtension.lowercased()
            guard try X02V041ResearchAdapter.assetUUID(asset.text("asset_id")) == snapshot.id,
                  try asset.text("original_sha256") == snapshot.contentSHA256,
                  try asset.integer("original_bytes") == snapshot.fileSizeBytes,
                  try asset.text("media_kind") == snapshot.kind.rawValue,
                  try asset.text("original_file_extension") == ext else {
                throw ResearchAdmissionError.invalid("receipt ordered original source binding")
            }
        }
    }
}

/// APP081/APP101: version-isolated local-only V03/V04 builder. No Photos API, live factory,
/// network client, DiaryDayResult, shared draft cleanup or UI entry point.
actor ResearchEvidencePackageBuilder {
    static let version = "ios-research-evidence-v0.3"
    private let root: URL
    private let store: FileRawAssetStore
    private let budget: ResearchEvidenceBudget
    private let revision: ResearchAlgorithmRevision
    private let fm = FileManager()

    init(baseURL: URL, store: FileRawAssetStore, budget: ResearchEvidenceBudget = .init(),
         revision: ResearchAlgorithmRevision = .r1) {
        root = baseURL.resolvingSymlinksInPath().appendingPathComponent(revision.evidenceDirectoryName, isDirectory: true)
        self.store = store; self.budget = budget; self.revision = revision
    }

    func build(selectedIDs: [UUID]) async throws -> ResearchEvidencePackage {
        try budget.validate()
        try Task.checkCancellation()
        guard !selectedIDs.isEmpty, selectedIDs.count <= budget.maxAssets,
              Set(selectedIDs).count == selectedIDs.count else { throw ResearchAdmissionError.invalid("explicit nonempty unique selection required") }
        let ledger = try await store.snapshot()
        let sources = try selectedIDs.map { id in
            let matches = ledger.assets.filter { $0.id == id }
            guard matches.count == 1, let asset = matches.first, asset.source == .photoLibraryTest else {
                throw ResearchAdmissionError.invalid("selection is not imported photo-library media")
            }
            return asset
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let rootInfo = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootInfo.isDirectory == true, rootInfo.isSymbolicLink != true else { throw ResearchAdmissionError.inaccessible }
        var protectedRoot = root, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try protectedRoot.setResourceValues(values)
        let id = UUID()
        let draft = root.appendingPathComponent(".draft-" + id.uuidString, isDirectory: true)
        let payload = draft.appendingPathComponent("payload", isDirectory: true)
        let scratch = draft.appendingPathComponent("scratch", isDirectory: true)
        let committed = root.appendingPathComponent(id.uuidString, isDirectory: true)
        try fm.createDirectory(at: draft, withIntermediateDirectories: false)
        // Only this invocation's generated directory is ever removed. No old archive is swept.
        defer { try? fm.removeItem(at: draft) }
        try fm.createDirectory(at: payload, withIntermediateDirectories: false)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
        var manifestAssets: [ResearchJSONValue] = [], frameCount = 0, frameBytes = 0
        for (index, source) in sources.enumerated() {
            try Task.checkCancellation()
            let ext = URL(fileURLWithPath: source.relativeMediaPath).pathExtension.lowercased()
            guard !ext.isEmpty, ext.count <= 12, ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
                throw ResearchAdmissionError.invalid("source extension")
            }
            let localCopy = scratch.appendingPathComponent(source.id.uuidString + "." + ext)
            let staged = try await store.stageResearchOriginal(id: source.id, destination: localCopy, byteLimit: budget.maxOriginalBytes)
            guard staged == source else { throw ResearchAdmissionError.invalid("selection changed while preparing") }
            let rendered = try await ResearchEvidenceRenderer.render(localCopy, kind: source.kind, revision: revision)
            try fm.removeItem(at: localCopy)
            frameCount += rendered.frames.count
            guard frameCount <= budget.maxFrames else { throw ResearchAdmissionError.invalid("frame budget") }
            let assetID = "asset_" + source.id.uuidString.lowercased()
            let folder = "evidence/" + assetID
            try fm.createDirectory(at: payload.appendingPathComponent(folder), withIntermediateDirectories: true)
            var frames: [ResearchJSONValue] = []
            for (frameIndex, frame) in rendered.frames.enumerated() {
                try Task.checkCancellation()
                frameBytes += frame.jpeg.count
                guard frameBytes <= budget.maxPayloadBytes else { throw ResearchAdmissionError.invalid("payload budget") }
                let path = folder + String(format: "/frame_%02d.jpg", frameIndex)
                try frame.jpeg.write(to: payload.appendingPathComponent(path), options: .atomic)
                frames.append(.object([
                    "frame_id": .string("frame_" + source.id.uuidString.lowercased() + String(format: "_%02d", frameIndex)),
                    "window_index": .number(Double(frame.sample.windowIndex)), "window_count": .number(Double(frame.sample.windowCount)),
                    "sample_role": .string(frame.sample.sampleRole), "canonical_offset_ms": .number(Double(frame.sample.canonicalOffsetMS)),
                    "source_timestamp_ms": frame.timestampMS.map { .number(Double($0)) } ?? .null,
                    "relative_path": .string(path), "sha256": .string(PinnedResearchSchema.digest(frame.jpeg)),
                    "width": .number(768), "height": .number(1_024), "spatial_transform": .string(revision.spatialTransform)]))
            }
            let windows = rendered.frames[0].sample.windowCount
            manifestAssets.append(.object([
                "asset_id": .string(assetID), "media_kind": .string(source.kind.rawValue), "media_source": .string("PHONE_LIBRARY_DAY_TEST"),
                "original_file_extension": .string(ext), "original_sha256": .string(source.contentSHA256),
                "original_bytes": .number(Double(source.fileSizeBytes)), "original_width": .number(Double(rendered.width)),
                "original_height": .number(Double(rendered.height)), "original_duration_ms": rendered.durationMS.map { .number(Double($0)) } ?? .null,
                "original_included": .bool(false), "sequence_index": .number(Double(index)), "logical_asset_duration_ms": .number(9_000),
                "materialized_video": .bool(false), "evidence_window_count": .number(Double(windows)),
                "evidence_sampling_profile": .string(source.kind == .photo ? "PHOTO_SINGLE_FRAME" : windows == 1 ? "VIDEO_SINGLE_WINDOW_THREE" : "VIDEO_MULTI_WINDOW_TWO_PER_WINDOW"),
                "frames": .array(frames)]))
        }
        let manifest = ResearchJSONValue.object([
            "bundle_version": .string(revision.bundleVersion), "research_only": .bool(true),
            "session": .object(["session_id": .string(id.uuidString.lowercased()),
                "exported_at": .string(ISO8601DateFormatter().string(from: Date())), "timezone": .string("TEST_DAY_NO_TIMEZONE")]),
            "device": .object(["device_id": .string("photo-library-test-device"), "hardware_revision": .string("IPHONE_PHOTO_LIBRARY"),
                "firmware_version": .string("NOT_APPLICABLE"),
                "sdk_version": .string(revision == .r1 ? Self.version : "ios-research-evidence-v0.4")]),
            "normalization": .object(["width": .number(768), "height": .number(1_024), "orientation": .string("PORTRAIT"),
                "aspect_ratio": .string("3:4"), "spatial_transform": .string(revision.spatialTransform),
                "temporal_transform": .string("PHONE_TEST_DURATION_WINDOWS_V01"), "evidence_profile_version": .string("PHONE_TEST_DURATION_WINDOWS_V01"),
                "canonical_frame_offsets_ms": .array([.number(1_500), .number(4_500), .number(7_500)])]),
            "assets": .array(manifestAssets)])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(manifest)
        let request = try X02V041ResearchAdapter(revision: revision).prepareRequest(manifestData: bytes, expectedRawAssetIDs: Set(selectedIDs))
        try bytes.write(to: payload.appendingPathComponent("bundle.json"), options: .atomic)
        let candidate = ResearchEvidencePackage(directory: payload, request: request, sources: sources, budget: budget)
        _ = try await candidate.checkedPayload(selectedIDs: selectedIDs, store: store)
        try Task.checkCancellation()
        try fm.moveItem(at: payload, to: committed)
        return .init(directory: committed, request: request, sources: sources, budget: budget)
    }
}
