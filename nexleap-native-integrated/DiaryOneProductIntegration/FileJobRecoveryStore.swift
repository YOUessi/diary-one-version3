import Darwin
import Foundation

/// APP097: additive, fail-closed local job journal. Never contains tokens or media bytes.
/// The manifest key also arbitrates fresh attempt IDs from concurrent client instances.
actor FileJobRecoveryStore {
    static let maximumRecordBytes = 512 * 1_024
    static let maximumDiscoveredRecords = 4_096
    nonisolated let storageBaseURL: URL
    private let root: URL
    private let writer: @Sendable (Data, URL) throws -> Void

    init(baseURL: URL, writer: @escaping @Sendable (Data, URL) throws -> Void = { data, url in
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }) {
        storageBaseURL = baseURL
        root = baseURL.appendingPathComponent("CloudJobAttemptsV1", isDirectory: true)
        self.writer = writer
    }

    func claim(authorization: JobServiceAuthorization, context: JobServiceContext) throws -> JobRecoveryRecord {
        try locked {
            guard try read(context.manifestSHA256) == nil else { throw ResearchTransportError.alreadySubmitted }
            let record = JobRecoveryRecord(authorization: authorization, context: context)
            try write(record)
            return record
        }
    }

    func load(manifestSHA256: String) throws -> JobRecoveryRecord? {
        try locked { try read(manifestSHA256) }
    }

    /// Discover keys only, never infer a replacement identity from a package or a receipt.
    /// A corrupt record remains discoverable so its later load reports the actual failure.
    func listManifestSHA256s() throws -> [String] {
        try locked {
            let fd = Darwin.open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw ResearchAdmissionError.inaccessible }
            guard let directory = fdopendir(fd) else {
                Darwin.close(fd)
                throw ResearchAdmissionError.inaccessible
            }
            defer { closedir(directory) }
            var keys: [String] = []
            while true {
                errno = 0
                guard let entry = readdir(directory) else {
                    guard errno == 0 else { throw ResearchAdmissionError.inaccessible }
                    break
                }
                let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                    pointer.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) {
                        String(cString: $0)
                    }
                }
                if name == "." || name == ".." || name == ".write-lock" { continue }
                guard keys.count < Self.maximumDiscoveredRecords,
                      name.hasPrefix("job-"), name.hasSuffix(".json") else {
                    throw ResearchAdmissionError.invalid("job journal discovery inventory")
                }
                let hash = String(name.dropFirst(4).dropLast(5))
                guard try filename(hash) == name else { throw ResearchAdmissionError.inaccessible }
                var info = stat()
                guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                      info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
                    throw ResearchAdmissionError.inaccessible
                }
                keys.append(hash)
            }
            return keys.sorted()
        }
    }

    func accept(_ attempt: JobServiceAttempt, manifestSHA256: String) throws -> JobRecoveryRecord {
        try update(manifestSHA256) { try $0.merge(attempt: attempt) }
    }

    func accept(_ job: JobServiceJob, manifestSHA256: String) throws -> JobRecoveryRecord {
        try update(manifestSHA256) { try $0.merge(job: job) }
    }

    func requestCancellation(manifestSHA256: String) throws -> JobRecoveryRecord {
        try update(manifestSHA256) { try $0.requestCancellation() }
    }

    func markResultSaved(id: String, manifestSHA256: String) throws -> JobRecoveryRecord {
        try update(manifestSHA256) { try $0.markResultSaved(id: id) }
    }

    /// Only this conditional pointer makes staged research bytes available to this use case.
    /// A newer cancellation, identity conflict or result revision wins over an in-flight save.
    func finalizeResult(id: String, expected: JobRecoveryRecord) throws -> JobRecoveryRecord {
        try expected.validate()
        return try update(expected.context.manifestSHA256) { current in
            guard current == expected, current.canReceiveResult else { throw ResearchAdmissionError.conflict }
            try current.markResultSaved(id: id)
        }
    }

    private func update(_ hash: String, _ mutation: (inout JobRecoveryRecord) throws -> Void) throws -> JobRecoveryRecord {
        try locked {
            guard var record = try read(hash) else { throw ResearchAdmissionError.inaccessible }
            try mutation(&record)
            try write(record)
            return record
        }
    }

    private func filename(_ hash: String) throws -> String {
        guard hash.count == 64, hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw ResearchAdmissionError.invalid("job journal key")
        }
        return "job-" + hash + ".json"
    }

    private func read(_ hash: String) throws -> JobRecoveryRecord? {
        let url = root.appendingPathComponent(try filename(hash))
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw ResearchAdmissionError.inaccessible
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_size > 0, info.st_size <= Self.maximumRecordBytes else {
            throw ResearchAdmissionError.inaccessible
        }
        var bytes = Data()
        while true {
            let chunk = try handle.read(upToCount: min(64 * 1_024, Self.maximumRecordBytes + 1 - bytes.count)) ?? Data()
            if chunk.isEmpty { break }
            bytes.append(chunk)
            guard bytes.count <= Self.maximumRecordBytes else { throw ResearchAdmissionError.inaccessible }
        }
        let record = try JSONDecoder().decode(JobRecoveryRecord.self, from: bytes)
        try record.validate()
        guard record.context.manifestSHA256 == hash else { throw ResearchAdmissionError.conflict }
        return record
    }

    private func write(_ record: JobRecoveryRecord) throws {
        try record.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(record)
        guard bytes.count <= Self.maximumRecordBytes else { throw ResearchAdmissionError.inaccessible }
        let url = root.appendingPathComponent(try filename(record.context.manifestSHA256))
        try writer(bytes, url)
        // A flush failure leaves the claim in place and blocks sending. No retry-delete path.
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { throw ResearchAdmissionError.inaccessible }
        defer { Darwin.close(fd) }
        guard fsync(fd) == 0 else { throw ResearchAdmissionError.inaccessible }
        // Atomic replacement also changes a directory entry. A failure here keeps the
        // local claim and blocks dispatch; it never turns uncertainty into permission.
        let directoryFD = Darwin.open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard directoryFD >= 0 else { throw ResearchAdmissionError.inaccessible }
        defer { Darwin.close(directoryFD) }
        guard fsync(directoryFD) == 0 else { throw ResearchAdmissionError.inaccessible }
        let parentFD = Darwin.open(root.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard parentFD >= 0 else { throw ResearchAdmissionError.inaccessible }
        defer { Darwin.close(parentFD) }
        guard fsync(parentFD) == 0 else { throw ResearchAdmissionError.inaccessible }
    }

    private func locked<T>(_ operation: () throws -> T) throws -> T {
        guard root.isFileURL else { throw ResearchAdmissionError.inaccessible }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        let properties = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard properties.isDirectory == true, properties.isSymbolicLink != true else {
            throw ResearchAdmissionError.inaccessible
        }
        var directory = root, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let fd = Darwin.open(root.appendingPathComponent(".write-lock").path,
            O_CREAT | O_RDWR | O_NOFOLLOW | O_NONBLOCK, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw ResearchAdmissionError.inaccessible }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, flock(fd, LOCK_EX) == 0 else {
            throw ResearchAdmissionError.inaccessible
        }
        defer { flock(fd, LOCK_UN) }
        return try operation()
    }
}
