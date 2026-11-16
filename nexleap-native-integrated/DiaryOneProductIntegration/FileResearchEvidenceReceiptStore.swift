import Darwin
import Foundation

/// APP107: an append-only index of packages the local builder already committed.
/// It contains no media, destination or cloud authority, and never rebuilds a
/// missing package. The receipt lives outside the sealed payload inventory.
actor FileResearchEvidenceReceiptStore {
    static let maximumReceiptBytes = 2 * 1_024 * 1_024
    private static let directoryName = "ResearchEvidenceReceiptsV1"
    private let baseURL: URL
    private let root: URL
    private let writer: @Sendable (Data, URL) throws -> Void

    init(baseURL: URL, writer: @escaping @Sendable (Data, URL) throws -> Void = { data, url in
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }) {
        // Do not resolve an unexpected link into an apparently trusted path.
        self.baseURL = baseURL
        root = baseURL.appendingPathComponent(Self.directoryName, isDirectory: true)
        self.writer = writer
    }

    func save(package: ResearchEvidencePackage) throws -> ResearchEvidenceReceipt {
        let receipt = try package.receiptSnapshot()
        let expected = packageURL(receipt)
        guard package.directory.isFileURL, package.directory.path == expected.path else {
            throw ResearchAdmissionError.invalid("package is outside the receipt store")
        }
        // Reading an existing package does not render it or reopen its originals.
        _ = try reopenPackage(receipt)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(receipt)
        guard bytes.count <= Self.maximumReceiptBytes else {
            throw ResearchAdmissionError.invalid("receipt byte budget")
        }
        let name = try filename(receipt.manifestSHA256)
        guard let saved = try withLockedRoot(create: true, { directoryFD, baseFD in
            if let existing = try read(receipt.manifestSHA256, directoryFD: directoryFD) {
                guard existing.receipt == receipt else { throw ResearchAdmissionError.conflict }
                // Retrying a failed durability acknowledgement must not rewrite
                // or delete the original index, even when its bytes are valid.
                try synchronize(name: name, directoryFD: directoryFD, baseFD: baseFD)
                return existing.receipt
            }
            let url = root.appendingPathComponent(name)
            // Writer failures propagate unchanged. No cleanup turns an uncertain
            // write into permission to replace a receipt or submit another job.
            try writer(bytes, url)
            try verifyDirectoryIdentity(root, descriptor: directoryFD)
            guard let stored = try read(receipt.manifestSHA256, directoryFD: directoryFD),
                  stored.bytes == bytes, stored.receipt == receipt else {
                throw ResearchAdmissionError.conflict
            }
            try FileManager.default.setAttributes([
                .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
                .posixPermissions: 0o600
            ], ofItemAtPath: url.path)
            var protectedFile = url, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try protectedFile.setResourceValues(values)
            try synchronize(name: name, directoryFD: directoryFD, baseFD: baseFD)
            guard let confirmed = try read(receipt.manifestSHA256, directoryFD: directoryFD),
                  confirmed.bytes == bytes, confirmed.receipt == receipt else {
                throw ResearchAdmissionError.conflict
            }
            return confirmed.receipt
        }) else { throw ResearchAdmissionError.inaccessible }
        return saved
    }

    func load(manifestSHA256: String) throws -> ResearchEvidenceReceipt? {
        _ = try filename(manifestSHA256)
        return try withLockedRoot(create: false) { directoryFD, _ in
            try read(manifestSHA256, directoryFD: directoryFD)?.receipt
        } ?? nil
    }

    func reopen(manifestSHA256: String) throws -> ResearchEvidencePackage {
        guard let receipt = try load(manifestSHA256: manifestSHA256) else {
            throw ResearchAdmissionError.inaccessible
        }
        return try reopenPackage(receipt)
    }

    private func packageURL(_ receipt: ResearchEvidenceReceipt) -> URL {
        baseURL.appendingPathComponent(receipt.revision.evidenceDirectoryName, isDirectory: true)
            .appendingPathComponent(receipt.packageID.uuidString, isDirectory: true)
    }

    private func reopenPackage(_ receipt: ResearchEvidenceReceipt) throws -> ResearchEvidencePackage {
        let directory = packageURL(receipt)
        let descriptor = try ResearchEvidenceIO.openDirectory(directory)
        defer { Darwin.close(descriptor) }
        let package = try ResearchEvidencePackage.reopen(directory: directory, receipt: receipt)
        try verifyDirectoryIdentity(directory, descriptor: descriptor)
        return package
    }

    private func filename(_ hash: String) throws -> String {
        try JobServiceValidation.hash(hash)
        return "receipt-" + hash + ".json"
    }

    private func read(_ hash: String, directoryFD: Int32) throws -> (receipt: ResearchEvidenceReceipt, bytes: Data)? {
        let name = try filename(hash)
        guard let bytes = try readBytes(name: name, directoryFD: directoryFD) else { return nil }
        let object = try JSONDecoder().decode(ResearchJSONValue.self, from: bytes)
        let keys: Set<String> = ["schemaVersion", "revision", "packageID", "sessionID", "manifestSHA256",
                                 "manifestByteCount", "sourceSnapshots", "budget"]
        guard let fields = object.object, Set(fields.keys) == keys else {
            throw ResearchAdmissionError.invalid("receipt fields")
        }
        let receipt = try JSONDecoder().decode(ResearchEvidenceReceipt.self, from: bytes)
        try receipt.validate()
        guard receipt.manifestSHA256 == hash else { throw ResearchAdmissionError.conflict }
        return (receipt, bytes)
    }

    private func readBytes(name: String, directoryFD: Int32) throws -> Data? {
        let descriptor = openat(directoryFD, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            if errno == ENOENT { return nil }
            throw ResearchAdmissionError.inaccessible
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var before = stat()
        guard fstat(descriptor, &before) == 0, before.st_mode & S_IFMT == S_IFREG,
              before.st_nlink == 1, before.st_size > 0, before.st_size <= Self.maximumReceiptBytes else {
            throw ResearchAdmissionError.invalid("receipt type, link or byte budget")
        }
        var bytes = Data()
        while let chunk = try handle.read(upToCount: 64 * 1_024), !chunk.isEmpty {
            try Task.checkCancellation()
            guard bytes.count <= Self.maximumReceiptBytes - chunk.count else {
                throw ResearchAdmissionError.invalid("receipt grew beyond budget")
            }
            bytes.append(chunk)
        }
        var after = stat(), path = stat()
        guard fstat(descriptor, &after) == 0,
              fstatat(directoryFD, name, &path, AT_SYMLINK_NOFOLLOW) == 0,
              after.st_mode & S_IFMT == S_IFREG, after.st_nlink == 1,
              path.st_mode & S_IFMT == S_IFREG, path.st_nlink == 1,
              before.st_dev == after.st_dev, before.st_ino == after.st_ino,
              before.st_size == after.st_size, after.st_size == bytes.count,
              path.st_dev == after.st_dev, path.st_ino == after.st_ino else {
            throw ResearchAdmissionError.conflict
        }
        return bytes
    }

    private func synchronize(name: String, directoryFD: Int32, baseFD: Int32) throws {
        try verifyDirectoryIdentity(root, descriptor: directoryFD)
        try verifyDirectoryIdentity(baseURL, descriptor: baseFD)
        let descriptor = openat(directoryFD, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw ResearchAdmissionError.inaccessible }
        defer { Darwin.close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink == 1, info.st_size > 0, info.st_size <= Self.maximumReceiptBytes,
              fsync(descriptor) == 0, fsync(directoryFD) == 0, fsync(baseFD) == 0 else {
            throw ResearchAdmissionError.inaccessible
        }
    }

    private func verifyDirectoryIdentity(_ url: URL, descriptor: Int32) throws {
        let current = try ResearchEvidenceIO.openDirectory(url)
        defer { Darwin.close(current) }
        var originalInfo = stat(), currentInfo = stat()
        guard fstat(descriptor, &originalInfo) == 0, fstat(current, &currentInfo) == 0,
              originalInfo.st_dev == currentInfo.st_dev, originalInfo.st_ino == currentInfo.st_ino else {
            throw ResearchAdmissionError.conflict
        }
    }

    /// A process lock also serializes independent actor/store instances. Reads
    /// never create a missing receipt root or discover packages by enumeration.
    private func withLockedRoot<T>(create: Bool, _ operation: (Int32, Int32) throws -> T) throws -> T? {
        guard let baseFD = try ResearchEvidenceIO.openDirectoryIfPresent(baseURL) else {
            if create { throw ResearchAdmissionError.inaccessible }
            return nil
        }
        defer { Darwin.close(baseFD) }
        if create, mkdirat(baseFD, Self.directoryName, S_IRWXU) != 0, errno != EEXIST {
            throw ResearchAdmissionError.inaccessible
        }
        let directoryFD = openat(baseFD, Self.directoryName, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directoryFD >= 0 else {
            if !create, errno == ENOENT { return nil }
            throw ResearchAdmissionError.inaccessible
        }
        defer { Darwin.close(directoryFD) }
        try verifyDirectoryIdentity(root, descriptor: directoryFD)
        if create {
            guard fchmod(directoryFD, S_IRWXU) == 0 else { throw ResearchAdmissionError.inaccessible }
            try FileManager.default.setAttributes([
                .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
            ], ofItemAtPath: root.path)
            var protectedRoot = root, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try protectedRoot.setResourceValues(values)
        }
        let lockFD = openat(directoryFD, ".write-lock", O_CREAT | O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC,
                            S_IRUSR | S_IWUSR)
        guard lockFD >= 0 else { throw ResearchAdmissionError.inaccessible }
        defer { Darwin.close(lockFD) }
        var lockInfo = stat()
        guard fstat(lockFD, &lockInfo) == 0, lockInfo.st_mode & S_IFMT == S_IFREG,
              lockInfo.st_nlink == 1, flock(lockFD, LOCK_EX) == 0 else {
            throw ResearchAdmissionError.inaccessible
        }
        defer { flock(lockFD, LOCK_UN) }
        try verifyDirectoryIdentity(root, descriptor: directoryFD)
        let value = try operation(directoryFD, baseFD)
        try verifyDirectoryIdentity(root, descriptor: directoryFD)
        return value
    }
}
