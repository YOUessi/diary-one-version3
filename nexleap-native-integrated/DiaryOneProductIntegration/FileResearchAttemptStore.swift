import Darwin
import Foundation

/// An append-only, version-separated research journal. No latest-day pointer,
/// promotion, deletion, note transfer, network retry or legacy archive migration.
actor FileResearchAttemptStore {
    private struct Envelope: Codable {
        let schemaVersion: Int
        let candidate: String
        let id: String
        let manifest: Data
        let rawAssetIDs: Set<UUID>
        let result: Data
    }
    private let rootURL: URL
    private let adapter: X02V041ResearchAdapter
    nonisolated let revision: ResearchAlgorithmRevision
    private let writer: @Sendable (Data, URL) throws -> Void

    init(baseURL: URL, adapter: X02V041ResearchAdapter,
         writer: @escaping @Sendable (Data, URL) throws -> Void = { data, url in
             try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
         }) {
        self.rootURL = baseURL.appendingPathComponent(adapter.revision.attemptDirectoryName, isDirectory: true)
        self.adapter = adapter
        self.revision = adapter.revision
        self.writer = writer
    }

    /// Repeating the same local save is harmless; it does not make API calls idempotent.
    func append(_ attempt: X02ResearchAttempt) throws {
        guard attempt.request.revision == revision else {
            throw ResearchAdmissionError.invalid("attempt store algorithm revision mismatch")
        }
        try withLock {
            if let existing = try read(attempt.id) {
                guard existing.request.manifestData == attempt.request.manifestData,
                      existing.resultData == attempt.resultData,
                      existing.request.rawAssetIDs == attempt.request.rawAssetIDs else {
                    throw ResearchAdmissionError.conflict
                }
                return
            }
            let record = Envelope(schemaVersion: 1, candidate: revision.candidate, id: attempt.id,
                manifest: attempt.request.manifestData, rawAssetIDs: attempt.request.rawAssetIDs, result: attempt.resultData)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try writer(encoder.encode(record), url(attempt.id))
        }
    }

    func load(id: String) throws -> X02ResearchAttempt? { try withLock { try read(id) } }

    private func url(_ id: String) throws -> URL {
        guard id.count == 64, id.allSatisfy({ "0123456789abcdef".contains($0) }) else {
            throw ResearchAdmissionError.invalid("attempt ID")
        }
        return rootURL.appendingPathComponent("attempt-" + id + ".json")
    }

    private func read(_ id: String) throws -> X02ResearchAttempt? {
        let path = try url(id)
        let attributes: [FileAttributeKey: Any]
        do { attributes = try FileManager.default.attributesOfItem(atPath: path.path) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { return nil }
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.int64Value <= 26 * 1_024 * 1_024 else {
            throw ResearchAdmissionError.invalid("attempt file type/size")
        }
        let record = try JSONDecoder().decode(Envelope.self, from: Data(contentsOf: path))
        guard record.schemaVersion == 1, record.candidate == revision.candidate, record.id == id else {
            throw ResearchAdmissionError.invalid("attempt envelope identity")
        }
        let request = try adapter.prepareRequest(manifestData: record.manifest, expectedRawAssetIDs: record.rawAssetIDs)
        let attempt = try adapter.admit(resultData: record.result, request: request)
        guard attempt.id == id else { throw ResearchAdmissionError.invalid("attempt run identity") }
        return attempt
    }

    private func withLock<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let type = try FileManager.default.attributesOfItem(atPath: rootURL.path)[.type] as? FileAttributeType
        guard type == .typeDirectory else { throw ResearchAdmissionError.inaccessible }
        var directory = rootURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let descriptor = Darwin.open(rootURL.appendingPathComponent(".write-lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw ResearchAdmissionError.inaccessible }
        defer { Darwin.close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw ResearchAdmissionError.inaccessible }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
    }
}
