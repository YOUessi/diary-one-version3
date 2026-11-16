import Darwin
import Foundation

enum ResearchDispatchState: String, Codable, Sendable {
    case outcomeUnconfirmed, responseRejected, admitted
}

struct ResearchDispatchRecord: Codable, Equatable, Sendable {
    let version: Int
    let candidate: String
    let manifestSHA256: String
    let sessionID: String
    let endpoint: URL
    var state: ResearchDispatchState
    var httpStatus: Int?
    var attemptID: String?
}

/// Durable fail-closed App dispatch guard, not server idempotency or an exactly-once guarantee.
/// It deliberately provides no clear/retry/delete method.
actor FileResearchDispatchStore {
    private let root: URL
    init(baseURL: URL) { root = baseURL.appendingPathComponent("X02ResearchDispatchV1", isDirectory: true) }

    func claim(_ request: ResearchRequestSnapshot, endpoint: URL) throws {
        try prepareRoot()
        let record = ResearchDispatchRecord(version: 1, candidate: request.revision.candidate,
            manifestSHA256: request.manifestSHA256, sessionID: request.sessionID, endpoint: endpoint,
            state: .outcomeUnconfirmed)
        let data = try JSONEncoder().encode(record)
        let path = try filename(request.manifestSHA256)
        // Exclusive create arbitrates separate actor instances/processes as well as double taps.
        let fd = Darwin.open(root.appendingPathComponent(path).path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            if errno == EEXIST { throw ResearchTransportError.alreadySubmitted }
            throw ResearchAdmissionError.inaccessible
        }
        defer { Darwin.close(fd) }
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.write(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw ResearchAdmissionError.inaccessible }
                offset += count
            }
        }
        guard fsync(fd) == 0 else { throw ResearchAdmissionError.inaccessible }
        // A failed/partial claim is retained and blocks dispatch; never erase it to enable a retry.
    }

    func load(manifestSHA256: String) throws -> ResearchDispatchRecord? {
        let path = try filename(manifestSHA256)
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) else { return nil }
        let bytes = try ResearchEvidenceIO.read(root: root, relativePath: path, limit: 64 * 1024)
        let record = try JSONDecoder().decode(ResearchDispatchRecord.self, from: bytes)
        // A shared guard must keep the true original candidate. Recognizing R2 does
        // not permit resubmission; an older R1-only reader also fails closed on it.
        guard record.version == 1,
              [ResearchAlgorithmRevision.r1.candidate, ResearchAlgorithmRevision.r2.candidate].contains(record.candidate),
              record.manifestSHA256 == manifestSHA256,
              (record.state == .admitted) == (record.attemptID != nil) else { throw ResearchAdmissionError.invalid("dispatch record") }
        return record
    }

    func finish(manifestSHA256: String, state: ResearchDispatchState, httpStatus: Int?, attemptID: String? = nil) throws {
        guard var record = try load(manifestSHA256: manifestSHA256), record.state == .outcomeUnconfirmed,
              state != .outcomeUnconfirmed, (state == .admitted) == (attemptID != nil) else {
            throw ResearchAdmissionError.conflict
        }
        record.state = state; record.httpStatus = httpStatus; record.attemptID = attemptID
        try JSONEncoder().encode(record).write(to: root.appendingPathComponent(filename(manifestSHA256)),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func filename(_ hash: String) throws -> String {
        guard hash.count == 64, hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw ResearchAdmissionError.invalid("dispatch hash")
        }
        return "dispatch-" + hash + ".json"
    }

    private func prepareRoot() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        guard try FileManager.default.attributesOfItem(atPath: root.path)[.type] as? FileAttributeType == .typeDirectory else {
            throw ResearchAdmissionError.inaccessible
        }
        var url = root, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
