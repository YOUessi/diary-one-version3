import AVFoundation
import Foundation

/// Exact ranges only. A short or unbound automatic clip stays a normal video;
/// importing a video never proves automatic or manual capture.
struct V4ClipRange: Codable, Equatable, Sendable {
    let startMS: Int
    let durationMS: Int
    static func hero(focusMS: Int, sourceSeconds: Double) throws -> Self {
        guard sourceSeconds.isFinite, sourceSeconds > 0, sourceSeconds * 1000 < Double(Int.max),
              focusMS >= 0, Double(focusMS) < sourceSeconds * 1000 else { throw V4IntegrationError.invalidLocalMedia }
        let total = Int((sourceSeconds * 1000).rounded(.down)), duration = min(2000, total)
        guard duration > 0 else { throw V4IntegrationError.invalidLocalMedia }
        return .init(startMS: min(max(0, focusMS - duration / 2), total - duration), durationMS: duration)
    }
    static func live(startMS: Int, endMS: Int, sourceSeconds: Double, focusMS: Int? = nil) throws -> Self {
        guard sourceSeconds.isFinite, sourceSeconds > 0, startMS >= 0, endMS > startMS,
              Double(endMS) <= sourceSeconds * 1000 + 1, endMS - startMS >= 2000 else {
            throw V4IntegrationError.invalidLocalMedia
        }
        let duration = min(5000, endMS - startMS)
        guard let focusMS else { return .init(startMS: startMS, durationMS: duration) }
        guard (startMS...endMS).contains(focusMS) else { throw V4IntegrationError.invalidLocalMedia }
        let centered = min(max(startMS, focusMS - duration / 2), endMS - duration)
        return .init(startMS: centered, durationMS: duration)
    }
}

/// Real video derivatives only. The original is hash-checked even on a cache hit.
/// Audio is retained in the file; the existing loop player controls muted playback.
actor V4DerivedMediaCache {
    let root: URL
    private struct Flight { let id: UUID; let task: Task<URL, Error> }
    private var tasks: [String: Flight] = [:]
    private var suspended = false
    init(root: URL) { self.root = root }
    func hero(source: URL, sourceHash: String, focusMS: Int) async throws -> URL {
        try await clip(source: source, sourceHash: sourceHash, role: "hero", focusMS: focusMS, startMS: nil, endMS: nil)
    }
    func live(source: URL, sourceHash: String, startMS: Int, endMS: Int) async throws -> URL {
        try await clip(source: source, sourceHash: sourceHash, role: "live", focusMS: nil, startMS: startMS, endMS: endMS)
    }
    func suspendAndWait() async {
        suspended = true
        let active = Array(tasks.values)
        for flight in active { flight.task.cancel() }
        for flight in active { _ = await flight.task.result }
        let ids = Set(active.map(\.id))
        tasks = tasks.filter { !ids.contains($0.value.id) }
    }
    func resume() { suspended = false }
    private func check() throws {
        try Task.checkCancellation()
        guard !suspended else { throw CancellationError() }
    }
    private func clip(source: URL, sourceHash: String, role: String, focusMS: Int?, startMS: Int?, endMS: Int?) async throws -> URL {
        try check()
        let (asset, seconds) = try await sourceAsset(source, hash: sourceHash)
        let range: V4ClipRange
        if role == "hero", let focusMS { range = try .hero(focusMS: focusMS, sourceSeconds: seconds) }
        else if role == "live", let startMS, let endMS { range = try .live(startMS: startMS, endMS: endMS, sourceSeconds: seconds) }
        else { throw V4IntegrationError.invalidResponse }
        let key = PinnedResearchSchema.digest(Data("clip-v2:\(role):\(sourceHash):\(range.startMS):\(range.durationMS)".utf8))
        if let flight = tasks[key] {
            let output = try await flight.task.value
            try check()
            return output
        }
        let id = UUID()
        let task = Task {
            do { return try await self.export(asset: asset, sourceHash: sourceHash, role: role, range: range, key: key) }
            catch V4IntegrationError.invalidLocalMedia { throw V4IntegrationError.derivedMediaUnavailable }
        }
        tasks[key] = .init(id: id, task: task)
        defer { if tasks[key]?.id == id { tasks.removeValue(forKey: key) } }
        let output = try await task.value
        try check()
        return output
    }
    private func sourceAsset(_ source: URL, hash sourceHash: String) async throws -> (AVURLAsset, Double) {
        do {
            guard source.isFileURL, sourceHash.count == 64,
                  sourceHash.allSatisfy({ "0123456789abcdef".contains($0) }) else { throw V4IntegrationError.invalidLocalMedia }
            let info = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true,
                  let size = info.fileSize, size > 0, size <= 512 * 1024 * 1024 else { throw V4IntegrationError.invalidLocalMedia }
            let currentHash = try await Task.detached(priority: .utility) {
                PinnedResearchSchema.digest(try Data(contentsOf: source, options: .mappedIfSafe))
            }.value
            try check()
            guard currentHash == sourceHash else { throw V4IntegrationError.invalidLocalMedia }
            let asset = AVURLAsset(url: source)
            let seconds = try await asset.load(.duration).seconds
            guard !(try await asset.loadTracks(withMediaType: .video)).isEmpty else { throw V4IntegrationError.invalidLocalMedia }
            try check()
            return (asset, seconds)
        }
        catch is CancellationError { throw CancellationError() }
        catch {
            try check()
            // Missing/unreadable originals and undecodable video are source
            // failures, never reasons to expose an unchecked fallback URL.
            throw V4IntegrationError.invalidLocalMedia
        }
    }
    private func export(asset: AVURLAsset, sourceHash: String, role: String, range: V4ClipRange, key: String) async throws -> URL {
        try check()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let rootInfo = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootInfo.isDirectory == true, rootInfo.isSymbolicLink != true else { throw V4IntegrationError.invalidLocalMedia }
        var folder = root, flags = URLResourceValues(); flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        let target = root.appendingPathComponent(key + ".mp4"), receiptFile = root.appendingPathComponent(key + ".json")
        try V4DerivedCacheEntry.validateDestinations(media: target, receipt: receiptFile)
        if let cached = try V4DerivedCacheEntry.cached(media: target, receipt: receiptFile,
            sourceHash: sourceHash, role: role, range: range) { return cached }
        let draft = root.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: draft) }
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw V4IntegrationError.invalidLocalMedia
        }
        exporter.timeRange = CMTimeRange(start: CMTime(value: Int64(range.startMS), timescale: 1000),
            duration: CMTime(value: Int64(range.durationMS), timescale: 1000))
        try await exporter.export(to: draft, as: .mp4)
        try check()
        try ordinaryFile(draft, maximum: 512 * 1024 * 1024)
        let output = AVURLAsset(url: draft), duration = try await output.load(.duration).seconds
        let tracks = try await output.loadTracks(withMediaType: .video)
        guard duration.isFinite, abs(duration - Double(range.durationMS) / 1000) < 0.15, !tracks.isEmpty else {
            throw V4IntegrationError.invalidLocalMedia
        }
        let sourceAudio = try await asset.loadTracks(withMediaType: .audio)
        let outputAudio = try await output.loadTracks(withMediaType: .audio)
        guard sourceAudio.isEmpty || !outputAudio.isEmpty else { throw V4IntegrationError.invalidLocalMedia }
        try check()
        let bytes = try Data(contentsOf: draft, options: .mappedIfSafe)
        let receipt = V4DerivedCacheEntry(version: 2, sourceHash: sourceHash, role: role, range: range,
            mediaHash: PinnedResearchSchema.digest(bytes))
        // Write media before receipt; an interrupted write is never a valid hit.
        try bytes.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try JSONEncoder().encode(receipt).write(to: receiptFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return target
    }
    private func ordinaryFile(_ url: URL, maximum: Int) throws {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, size > 0, size <= maximum else { throw V4IntegrationError.invalidLocalMedia }
    }
}
