import Darwin
import Foundation

/// Nickname and the normalized avatar are one protected atomic record, with no avatar history.
/// A process-independent file lock covers read/compare/write across distinct store instances.
actor FileLocalProfileStore: LocalProfileStore {
    private struct Header: Decodable { let schemaVersion: Int }
    private struct Record: Codable {
        let schemaVersion: Int
        let version: Int
        let displayName: String
        let avatarJPEG: Data?
    }

    // Covers maximum avatar base64, worst-case escaped name, and fixed JSON fields.
    static let maximumRecordBytes = 768 * 1_024
    private let rootURL: URL
    private let writeData: @Sendable (Data, URL) throws -> Void

    init(rootURL: URL, writeData: @escaping @Sendable (Data, URL) throws -> Void = { data, url in
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }) {
        self.rootURL = rootURL
        self.writeData = writeData
    }

    func load() throws -> LocalProfileSnapshot {
        try translatingIOErrors { try withLock { try readSnapshot() } }
    }

    func save(displayName: String, avatarJPEG: Data?, expectedVersion: Int) throws -> LocalProfileSnapshot {
        try LocalProfileRules.validate(displayName: displayName, avatarJPEG: avatarJPEG)
        return try translatingIOErrors {
            try withLock {
                let current = try readSnapshot()
                guard expectedVersion >= 0, expectedVersion < Int.max, current.version == expectedVersion else {
                    throw LocalProfileStoreError.conflict
                }
                let next = LocalProfileSnapshot(version: expectedVersion + 1,
                                                displayName: displayName, avatarJPEG: avatarJPEG)
                let record = Record(schemaVersion: 1, version: next.version,
                                    displayName: next.displayName, avatarJPEG: next.avatarJPEG)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
                let data = try encoder.encode(record)
                guard data.count <= Self.maximumRecordBytes else { throw LocalProfileStoreError.corrupt }
                try writeData(data, recordURL)
                return next
            }
        }
    }

    private var recordURL: URL { rootURL.appendingPathComponent("profile.json") }

    private func readSnapshot() throws -> LocalProfileSnapshot {
        // Missing is the only read outcome that means initial profile. Refuse symlinks and
        // nonregular files; bound reads even if an external writer changes the file size.
        let descriptor = Darwin.open(recordURL.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else {
            if errno == ENOENT { return .initial }
            throw LocalProfileStoreError.inaccessible
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw LocalProfileStoreError.inaccessible
        }
        guard info.st_size >= 0, info.st_size <= Int64(Self.maximumRecordBytes) else {
            throw LocalProfileStoreError.corrupt
        }
        var data = Data()
        data.reserveCapacity(Int(info.st_size))
        while true {
            let remaining = Self.maximumRecordBytes + 1 - data.count
            let chunk = try handle.read(upToCount: min(64 * 1_024, remaining)) ?? Data()
            if chunk.isEmpty { break }
            data.append(chunk)
            guard data.count <= Self.maximumRecordBytes else { throw LocalProfileStoreError.corrupt }
        }
        let decoder = JSONDecoder()
        let header: Header
        do { header = try decoder.decode(Header.self, from: data) }
        catch { throw LocalProfileStoreError.corrupt }
        guard header.schemaVersion == 1 else { throw LocalProfileStoreError.unsupportedSchema }
        let record: Record
        do { record = try decoder.decode(Record.self, from: data) }
        catch { throw LocalProfileStoreError.corrupt }
        guard record.version >= 1 else { throw LocalProfileStoreError.corrupt }
        do { try LocalProfileRules.validate(displayName: record.displayName, avatarJPEG: record.avatarJPEG) }
        catch { throw LocalProfileStoreError.corrupt }
        return LocalProfileSnapshot(version: record.version, displayName: record.displayName,
                                    avatarJPEG: record.avatarJPEG)
    }

    /// Deliberately synchronous: there is no await/reentrancy between comparison and write.
    private func withLock<T>(_ body: () throws -> T) throws -> T {
        guard rootURL.isFileURL else { throw LocalProfileStoreError.inaccessible }
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let rootValues = try rootURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw LocalProfileStoreError.inaccessible
        }
        var directory = rootURL
        var protection = URLResourceValues()
        protection.isExcludedFromBackup = true
        try directory.setResourceValues(protection)
        let descriptor = Darwin.open(rootURL.appendingPathComponent(".write-lock").path,
                                     O_CREAT | O_RDWR | O_NOFOLLOW | O_NONBLOCK, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw LocalProfileStoreError.inaccessible }
        defer { Darwin.close(descriptor) }
        var lockInfo = stat()
        guard fstat(descriptor, &lockInfo) == 0, (lockInfo.st_mode & S_IFMT) == S_IFREG,
              flock(descriptor, LOCK_EX) == 0 else { throw LocalProfileStoreError.inaccessible }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
    }

    private func translatingIOErrors<T>(_ body: () throws -> T) throws -> T {
        do { return try body() }
        catch let error as LocalProfileStoreError { throw error }
        catch { throw LocalProfileStoreError.inaccessible }
    }
}
