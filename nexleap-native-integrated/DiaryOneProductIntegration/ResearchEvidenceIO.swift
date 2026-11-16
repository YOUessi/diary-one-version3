import CryptoKit
import Darwin
import Foundation

/// Opens each relative component without following links. Never enumerates a photo library.
enum ResearchEvidenceIO {
    /// Check the entire path for links in one kernel lookup. The iOS sandbox
    /// allows traversal to the app container without read access to its ancestors.
    static func openDirectoryIfPresent(_ url: URL) throws -> Int32? {
        guard url.isFileURL, url.path.hasPrefix("/"), url.path == url.standardizedFileURL.path else {
            throw ResearchAdmissionError.invalid("unsafe directory root")
        }
        let parts = url.path.split(separator: "/").map(String.init)
        guard !parts.contains(where: { $0 == "." || $0 == ".." || $0.contains("\0") }) else {
            throw ResearchAdmissionError.invalid("unsafe directory component")
        }
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC
        #if os(iOS)
        // Foundation can spell the process's own container through the system
        // /var alias. Open only the OS-issued container as the trusted anchor.
        // The kernel still rejects every link in the caller-supplied suffix.
        let home = NSHomeDirectory()
        let homePath = URL(fileURLWithPath: home, isDirectory: true).resolvingSymlinksInPath().path
        if url.path.hasPrefix("/var/"), url.path == homePath || url.path.hasPrefix(homePath + "/") {
            let homeFD = open(home, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard homeFD >= 0 else { throw ResearchAdmissionError.inaccessible }
            if url.path == homePath { return homeFD }
            defer { close(homeFD) }
            let relativePath = String(url.path.dropFirst(homePath.count + 1))
            return try directoryIfPresent(openat(homeFD, relativePath, flags))
        }
        #endif
        return try directoryIfPresent(open(url.path, flags))
    }

    private static func directoryIfPresent(_ descriptor: Int32) throws -> Int32? {
        guard descriptor >= 0 else {
            if errno == ENOENT { return nil }
            throw ResearchAdmissionError.inaccessible
        }
        return descriptor
    }

    static func openDirectory(_ url: URL) throws -> Int32 {
        guard let descriptor = try openDirectoryIfPresent(url) else { throw ResearchAdmissionError.inaccessible }
        return descriptor
    }
    static func components(_ path: String) throws -> [String] {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !path.contains("\\"), !path.contains(":"), !path.contains("%"), !path.contains("\0"),
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw ResearchAdmissionError.invalid("unsafe evidence path")
        }
        return parts
    }

    private static func openFile(root: URL, relativePath: String, limit: Int,
                                 strictRoot: Bool = true) throws -> FileHandle {
        let parts = try components(relativePath)
        var directory: Int32
        if strictRoot {
            directory = try openDirectory(root)
        } else {
            // Existing imported-library roots may use a platform-provided /var
            // alias. Preserve original staging semantics; receipt/package reads
            // never use this compatibility branch and reject linked ancestors.
            directory = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard directory >= 0 else { throw ResearchAdmissionError.inaccessible }
        }
        defer { close(directory) }
        for part in parts.dropLast() {
            let next = openat(directory, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard next >= 0 else { throw ResearchAdmissionError.inaccessible }
            close(directory)
            directory = next
        }
        let descriptor = openat(directory, parts.last!, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw ResearchAdmissionError.inaccessible }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_nlink == 1, info.st_size > 0, info.st_size <= limit else {
            close(descriptor)
            throw ResearchAdmissionError.invalid("file type or byte budget")
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    static func read(root: URL, relativePath: String, limit: Int) throws -> Data {
        let handle = try openFile(root: root, relativePath: relativePath, limit: limit)
        defer { try? handle.close() }
        var data = Data()
        while let chunk = try handle.read(upToCount: 64 * 1_024), !chunk.isEmpty {
            try Task.checkCancellation()
            guard data.count <= limit - chunk.count else { throw ResearchAdmissionError.invalid("file grew beyond budget") }
            data.append(chunk)
        }
        guard !data.isEmpty else { throw ResearchAdmissionError.invalid("empty file") }
        return data
    }

    static func copyOriginal(root: URL, relativePath: String, destination: URL,
                             expectedBytes: Int64, expectedSHA256: String, limit: Int) throws {
        guard expectedBytes > 0, expectedBytes <= limit else { throw ResearchAdmissionError.invalid("original byte budget") }
        let source = try openFile(root: root, relativePath: relativePath, limit: limit, strictRoot: false)
        defer { try? source.close() }
        let descriptor = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw ResearchAdmissionError.inaccessible }
        let output = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? output.close() }
        var hasher = SHA256(), count = 0
        while let chunk = try source.read(upToCount: 64 * 1_024), !chunk.isEmpty {
            try Task.checkCancellation()
            guard count <= limit - chunk.count else { throw ResearchAdmissionError.invalid("original grew beyond budget") }
            count += chunk.count
            hasher.update(data: chunk)
            try output.write(contentsOf: chunk)
        }
        let hash = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard Int64(count) == expectedBytes, hash == expectedSHA256 else {
            throw ResearchAdmissionError.invalid("original changed since import")
        }
        try output.synchronize()
    }

    static func exactInventory(root: URL, files: Set<String>) throws {
        var expected = files
        for file in files {
            let parts = try components(file)
            for count in 1..<parts.count { expected.insert(parts.prefix(count).joined(separator: "/")) }
        }
        var seen = Set<String>()
        func visit(_ descriptor: Int32, prefix: String) throws {
            let duplicate = dup(descriptor)
            guard duplicate >= 0 else { throw ResearchAdmissionError.inaccessible }
            guard let stream = fdopendir(duplicate) else {
                close(duplicate); throw ResearchAdmissionError.inaccessible
            }
            defer { closedir(stream) }
            while true {
                errno = 0
                guard let entry = readdir(stream) else {
                    guard errno == 0 else { throw ResearchAdmissionError.inaccessible }
                    break
                }
                let name = withUnsafePointer(to: &entry.pointee.d_name) {
                    $0.withMemoryRebound(to: CChar.self, capacity: 1_024) { String(cString: $0) }
                }
                if name == "." || name == ".." { continue }
                try Task.checkCancellation()
                let path = prefix + name
                guard expected.contains(path), seen.insert(path).inserted else {
                    throw ResearchAdmissionError.invalid("undeclared package entry")
                }
                var info = stat()
                guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw ResearchAdmissionError.inaccessible }
                if files.contains(path) {
                    guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
                        throw ResearchAdmissionError.invalid("package file type or link")
                    }
                } else {
                    guard info.st_mode & S_IFMT == S_IFDIR else { throw ResearchAdmissionError.invalid("package directory type") }
                    let child = openat(descriptor, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                    guard child >= 0 else { throw ResearchAdmissionError.inaccessible }
                    defer { close(child) }
                    try visit(child, prefix: path + "/")
                }
            }
        }
        let descriptor = try openDirectory(root)
        defer { close(descriptor) }
        try visit(descriptor, prefix: "")
        guard seen == expected else { throw ResearchAdmissionError.invalid("missing package entry") }
    }
}
