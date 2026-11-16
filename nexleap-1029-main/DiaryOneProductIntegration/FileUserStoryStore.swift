import Foundation
import Darwin

/// APP047: atomic per-note revision history, independent of algorithm/raw archives.
/// The lock covers read + compare + write across distinct store instances in this process.
actor FileUserStoryStore: UserStoryStore {
    struct Revision: Codable, Equatable, Sendable {
        let version: Int
        let text: String? // nil is a recoverable removal revision, never a blank-save shortcut.
        let savedAt: Date
    }
    private struct Record: Codable {
        let schemaVersion: Int
        let reference: MemoryReference
        var revisions: [Revision]
    }

    private let rootURL: URL
    private let writeData: @Sendable (Data, URL) throws -> Void

    init(rootURL: URL, writeData: @escaping @Sendable (Data, URL) throws -> Void = { data, url in
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }) {
        self.rootURL = rootURL
        self.writeData = writeData
    }

    func load(for reference: MemoryReference) throws -> UserStorySnapshot {
        try withLock {
            snapshot(try read(reference))
        }
    }

    func save(_ text: String, for reference: MemoryReference, expectedVersion: Int) throws -> UserStorySnapshot {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw UserStoryStoreError.invalidText
        }
        // Preserve the exact input; trimming is only a validation check.
        return try append(text, reference, expectedVersion)
    }

    func remove(for reference: MemoryReference, expectedVersion: Int) throws -> UserStorySnapshot {
        try append(nil, reference, expectedVersion)
    }

    func history(for reference: MemoryReference) throws -> [Revision] {
        try withLock { try read(reference).revisions }
    }

    private func append(_ text: String?, _ reference: MemoryReference, _ expected: Int) throws -> UserStorySnapshot {
        try withLock {
            var record = try read(reference)
            let previous = snapshot(record)
            guard previous.version == expected, expected < Int.max else {
                throw UserStoryStoreError.conflict
            }
            if text == nil, previous.text == nil { return previous }
            record.revisions.append(Revision(version: expected + 1, text: text, savedAt: Date()))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try writeData(encoder.encode(record), recordURL(reference))
            return snapshot(record)
        }
    }

    private func snapshot(_ record: Record) -> UserStorySnapshot {
        guard let last = record.revisions.last else { return .empty }
        return UserStorySnapshot(version: last.version, text: last.text)
    }

    private func recordURL(_ reference: MemoryReference) -> URL {
        rootURL.appendingPathComponent(reference.id + ".json")
    }

    private func read(_ reference: MemoryReference) throws -> Record {
        let url = recordURL(reference)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return Record(schemaVersion: 1, reference: reference, revisions: [])
        }
        let record: Record
        do { record = try JSONDecoder().decode(Record.self, from: data) }
        catch { throw UserStoryStoreError.corrupt }
        guard record.schemaVersion == 1 else { throw UserStoryStoreError.unsupportedSchema }
        guard record.reference == reference, !record.revisions.isEmpty,
              record.revisions.enumerated().allSatisfy({ $0.element.version == $0.offset + 1 }),
              record.revisions.allSatisfy({ $0.text.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? true })
        else { throw UserStoryStoreError.corrupt }
        return record
    }

    /// Synchronous critical section deliberately contains no await/reentrancy point.
    private func withLock<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        var directory = rootURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let lockPath = rootURL.appendingPathComponent(".write-lock").path
        let descriptor = Darwin.open(lockPath, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw UserStoryStoreError.inaccessible }
        defer { Darwin.close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw UserStoryStoreError.inaccessible }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
    }
}
