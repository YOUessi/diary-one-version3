import Foundation

/// Explicit generation commands only. Creating this service never uploads or
/// generates artwork, and does not add actions to the frozen product pages.
actor V4ShareArtifactService {
    enum Operation: String, Codable, Equatable, Sendable { case collage, illustration }
    typealias Renderer = @Sendable (Operation, [Data], String?, String?) async throws -> Data
    private struct Input: Codable, Equatable, Sendable {
        let asset: RawAsset
        let frameID: String
        let timestampMS: Int?
        var sourceFrameIndex: Int? = nil
        var evidenceSHA256: String? = nil
    }
    private struct Plan: Codable, Equatable, Sendable {
        let version: Int
        let scope: String
        let jobID: String
        let revisionID: String
        let sessionID: String
        let manifestHash: String
        let chapterID: String
        let operation: Operation
        let style: String?
        let title: String?
        let inputs: [Input]
    }
    private struct Receipt: Codable { let plan: Plan; let imageHash: String }
    private struct Flight { let id: UUID; let task: Task<URL, Error> }
    private let scope: String
    private let root: URL
    private let rawRoot: URL
    private let store: FileRawAssetStore
    private let repository: V4ChapterRepository
    private let client: V4BFFClient
    private let renderer: Renderer?
    private var flights: [String: Flight] = [:]
    private var suspended = false

    init(scope: String, root: URL, rawRoot: URL, store: FileRawAssetStore,
         repository: V4ChapterRepository, client: V4BFFClient, renderer: Renderer? = nil) {
        self.scope = scope; self.root = root; self.rawRoot = rawRoot
        self.store = store; self.repository = repository; self.client = client; self.renderer = renderer
    }
    func cancel() {
        suspended = true
        for flight in flights.values { flight.task.cancel() }
    }
    func suspendAndWait() async {
        cancel()
        let active = Array(flights.values)
        for flight in active { _ = await flight.task.result }
        let ids = Set(active.map(\.id))
        flights = flights.filter { !ids.contains($0.value.id) }
    }
    func resume() { suspended = false }

    func collage(revisionID: String, chapterID: String, assetIDs: [String]) async throws -> URL {
        guard (1...4).contains(assetIDs.count) else { throw V4IntegrationError.resourceLimit }
        return try await generate(revisionID: revisionID, chapterID: chapterID,
            assetIDs: assetIDs, operation: .collage, style: nil, title: nil)
    }
    func illustration(revisionID: String, chapterID: String, assetID: String,
                      style: V4BackendServices.IllustrationStyle, title: String) async throws -> URL {
        guard title.utf8.count <= 4096 else { throw V4IntegrationError.resourceLimit }
        return try await generate(revisionID: revisionID, chapterID: chapterID,
            assetIDs: [assetID], operation: .illustration, style: style.rawValue, title: title)
    }

    private func credential() throws -> V4Credential {
        try Task.checkCancellation()
        guard UUID(uuidString: scope) != nil, client.expectedScope == scope,
              let saved = try client.vault.read(), saved.scope == scope else { throw V4IntegrationError.unauthorized }
        return saved
    }
    private func check(_ expected: V4Credential) throws {
        guard !suspended else { throw CancellationError() }
        try Task.checkCancellation()
        guard try client.vault.read() == expected else { throw CancellationError() }
    }
    private func generate(revisionID: String, chapterID: String, assetIDs: [String],
                          operation: Operation, style: String?, title: String?) async throws -> URL {
        guard !suspended else { throw CancellationError() }
        let binding = try credential()
        let ids = assetIDs.map { $0.lowercased() }
        guard UUID(uuidString: revisionID) != nil, !chapterID.isEmpty,
              Set(ids).count == ids.count else {
            throw V4IntegrationError.invalidResponse
        }
        let revisions = try await repository.revisions()
        try check(binding)
        guard let saved = revisions.first(where: { $0.revisionID == revisionID }), saved.scope == scope,
              saved.status == "succeeded", let result = saved.result,
              result.session_id == saved.sessionID, result.bundle_manifest_sha256 == saved.manifestSHA256,
              let editor = result.editor,
              ["READY_PRIMARY_COPY", "READY_WITH_ITEM_BLOCKS"].contains(result.delivery_state),
              let chapter = result.chapters.first(where: { $0.id == chapterID }) else { throw V4IntegrationError.invalidResponse }
        try V4ResultMediaBinding.validate(chapter, saved: saved, editor: editor)
        let ledger = try await store.snapshot()
        try check(binding)
        var inputs: [Input] = []
        for id in ids {
            let matches = chapter.selected_media.filter {
                (editor == .direct && $0.representative_frame_id == id) || $0.asset_id.lowercased() == id
            }
            guard matches.count == 1, let media = matches.first,
                  !inputs.contains(where: { $0.frameID == media.representative_frame_id }),
                  let asset = saved.assets.first(where: { $0.id.uuidString.lowercased() == media.asset_id.lowercased() }),
                  ledger.assets.filter({ $0.id == asset.id }) == [asset] else { throw V4IntegrationError.invalidLocalMedia }
            inputs.append(.init(asset: asset, frameID: media.representative_frame_id,
                timestampMS: saved.frameTimesMS[media.representative_frame_id],
                sourceFrameIndex: saved.directFrames?[media.representative_frame_id]?.index,
                evidenceSHA256: saved.directFrames?[media.representative_frame_id]?.sha256))
        }
        let plan = Plan(version: 1, scope: scope, jobID: saved.jobID, revisionID: saved.revisionID,
            sessionID: saved.sessionID, manifestHash: saved.manifestSHA256, chapterID: chapterID,
            operation: operation, style: style, title: title, inputs: inputs)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let key = PinnedResearchSchema.digest(try encoder.encode(plan))
        if let cached = try cached(plan: plan, key: key) { try check(binding); return cached }
        if let flight = flights[key] {
            let result = try await flight.task.value
            try check(binding)
            return result
        }
        let id = UUID()
        let task = Task { try await self.render(plan, key: key, binding: binding) }
        flights[key] = Flight(id: id, task: task)
        defer { if flights[key]?.id == id { flights.removeValue(forKey: key) } }
        let url = try await task.value
        try check(binding)
        return url
    }
    private func cached(plan: Plan, key: String) throws -> URL? {
        guard FileManager.default.fileExists(atPath: root.path) else { return nil }
        try ordinaryDirectory(root)
        let file = root.appendingPathComponent(key + ".json"), image = root.appendingPathComponent(key + ".jpg")
        guard FileManager.default.fileExists(atPath: file.path), FileManager.default.fileExists(atPath: image.path) else { return nil }
        try ordinaryFile(file, limit: 128 * 1024)
        try ordinaryFile(image, limit: 10 * 1024 * 1024)
        let receipt = try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: file))
        guard receipt.plan == plan else { throw V4IntegrationError.invalidResponse }
        let bytes = try Data(contentsOf: image)
        guard PinnedResearchSchema.digest(bytes) == receipt.imageHash else { throw V4IntegrationError.invalidResponse }
        try V4BackendServices.validateJPEG(bytes)
        return image
    }
    private func render(_ plan: Plan, key: String, binding: V4Credential) async throws -> URL {
        var images: [Data] = []
        for input in plan.inputs {
            try check(binding)
            let asset = input.asset
            guard asset.fileSizeBytes > 0, asset.fileSizeBytes <= 512 * 1024 * 1024 else { throw V4IntegrationError.resourceLimit }
            let source = try await store.mediaURL(for: asset)
            try check(binding)
            let resolved = source.resolvingSymlinksInPath().standardizedFileURL
            let boundary = rawRoot.resolvingSymlinksInPath().standardizedFileURL.path + "/"
            guard resolved.path.hasPrefix(boundary) else { throw V4IntegrationError.invalidLocalMedia }
            try ordinaryFile(resolved, limit: 512 * 1024 * 1024)
            let original = try Data(contentsOf: resolved, options: .mappedIfSafe)
            guard Int64(original.count) == asset.fileSizeBytes,
                  PinnedResearchSchema.digest(original) == asset.contentSHA256 else { throw V4IntegrationError.invalidLocalMedia }
            let rendered = try await ResearchEvidenceRenderer.render(resolved, kind: asset.kind, revision: .r2)
            try check(binding)
            guard let index = input.sourceFrameIndex ?? Int(input.frameID.split(separator: "_").last ?? ""), rendered.frames.indices.contains(index),
                  input.sourceFrameIndex != nil || input.frameID == "frame_\(asset.id.uuidString.lowercased())_" + String(format: "%02d", index) else {
                throw V4IntegrationError.invalidResponse
            }
            let frame = rendered.frames[index]
            if let hash = input.evidenceSHA256, PinnedResearchSchema.digest(frame.jpeg) != hash {
                throw V4IntegrationError.invalidResponse
            }
            guard (asset.kind == .photo ? index == 0 : input.timestampMS != nil && input.timestampMS == frame.timestampMS) else {
                throw V4IntegrationError.invalidResponse
            }
            try V4BackendServices.validateJPEG(frame.jpeg)
            images.append(frame.jpeg)
        }
        try await validateLedger(plan.inputs, binding: binding)
        try check(binding)
        let bytes: Data
        if let renderer { bytes = try await renderer(plan.operation, images, plan.style, plan.title) }
        else {
            let services = V4BackendServices(client: client)
            switch plan.operation {
            case .collage: bytes = try await services.collage(images: images)
            case .illustration:
                guard let style = plan.style.flatMap(V4BackendServices.IllustrationStyle.init(rawValue:)),
                      let image = images.first, let title = plan.title else { throw V4IntegrationError.invalidResponse }
                bytes = try await services.illustration(image: image, style: style, title: title)
            }
        }
        try await validateLedger(plan.inputs, binding: binding)
        try check(binding)
        try V4BackendServices.validateJPEG(bytes)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try ordinaryDirectory(root)
        var folder = root, flags = URLResourceValues(); flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        let image = root.appendingPathComponent(key + ".jpg")
        try bytes.write(to: image, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try JSONEncoder().encode(Receipt(plan: plan, imageHash: PinnedResearchSchema.digest(bytes)))
            .write(to: root.appendingPathComponent(key + ".json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        // Derived artifacts only. Cache pressure must not remove originals or
        // turn a successfully generated result into a failed user operation.
        try? trimCache(keeping: key)
        return image
    }
    private func validateLedger(_ inputs: [Input], binding: V4Credential) async throws {
        let snapshot = try await store.snapshot()
        try check(binding)
        guard inputs.allSatisfy({ input in snapshot.assets.filter { $0.id == input.asset.id } == [input.asset] }) else {
            throw V4IntegrationError.invalidLocalMedia
        }
    }
    private func trimCache(keeping key: String) throws {
        let files = try FileManager.default.contentsOfDirectory(at: root,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isSymbolicLinkKey, .isRegularFileKey])
        var images: [(url: URL, bytes: Int, date: Date)] = []
        for file in files where file.pathExtension == "jpg" {
            let stem = file.deletingPathExtension().lastPathComponent
            guard stem.count == 64, stem.allSatisfy({ "0123456789abcdef".contains($0) }) else { continue }
            let info = try file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isSymbolicLinkKey, .isRegularFileKey])
            guard info.isSymbolicLink != true, info.isRegularFile == true else { continue }
            images.append((file, info.fileSize ?? 0, info.contentModificationDate ?? .distantPast))
        }
        var bytes = images.reduce(0) { $0 + $1.bytes }, count = images.count
        for item in images.sorted(by: { $0.date < $1.date }) where count > 64 || bytes > 128 * 1024 * 1024 {
            let stem = item.url.deletingPathExtension().lastPathComponent
            guard stem != key else { continue }
            try FileManager.default.removeItem(at: item.url)
            try? FileManager.default.removeItem(at: root.appendingPathComponent(stem + ".json"))
            bytes -= item.bytes; count -= 1
        }
    }
    private func ordinaryDirectory(_ url: URL) throws {
        let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else { throw V4IntegrationError.invalidLocalMedia }
    }
    private func ordinaryFile(_ url: URL, limit: Int) throws {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let bytes = info.fileSize, bytes > 0, bytes <= limit else { throw V4IntegrationError.invalidLocalMedia }
    }
}
