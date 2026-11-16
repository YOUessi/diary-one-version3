import Foundation

struct DiaryArchiveSnapshot: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var updatedAt: Date
    var results: [DiaryDayResult]
    var runs: [DiaryPipelineRun]

    static var empty: DiaryArchiveSnapshot {
        DiaryArchiveSnapshot(
            schemaVersion: currentSchemaVersion,
            updatedAt: Date(timeIntervalSince1970: 0),
            results: [],
            runs: []
        )
    }
}

enum DiaryArchiveError: LocalizedError {
    case unsupportedSchema(Int)
    case duplicateResult(String)
    case conflictingResult(String)

    var errorDescription: String? {
        switch self {
        case let .unsupportedSchema(version):
            return "This memory archive uses an unsupported schema version (\(version))."
        case let .duplicateResult(id):
            return "The memory result \(id) has already been saved."
        case let .conflictingResult(id):
            return "The saved memory result \(id) conflicts with this publication."
        }
    }
}

actor FileDiaryArchive {
    private let rootURL: URL
    private let archiveURL: URL
    private let fileManager = FileManager()
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(rootURL: URL) {
        self.rootURL = rootURL
        self.archiveURL = rootURL.appendingPathComponent("diary-archive.json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    static func live() throws -> FileDiaryArchive {
        let applicationSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return FileDiaryArchive(
            rootURL: applicationSupport
                .appendingPathComponent("DiaryOne", isDirectory: true)
                .appendingPathComponent("DiaryArchive", isDirectory: true)
        )
    }

    func snapshot() throws -> DiaryArchiveSnapshot {
        try prepare()
        guard fileManager.fileExists(atPath: archiveURL.path) else { return .empty }
        let decoded = try decoder.decode(
            DiaryArchiveSnapshot.self,
            from: Data(contentsOf: archiveURL)
        )
        guard decoded.schemaVersion == DiaryArchiveSnapshot.currentSchemaVersion else {
            throw DiaryArchiveError.unsupportedSchema(decoded.schemaVersion)
        }
        return decoded
    }

    func upsertRun(_ run: DiaryPipelineRun) throws {
        var archive = try snapshot()
        if let index = archive.runs.firstIndex(where: { $0.id == run.id }) {
            archive.runs[index] = run
        } else {
            archive.runs.append(run)
        }
        archive.updatedAt = Date()
        try persist(archive)
    }

    func appendResult(_ result: DiaryDayResult, completing run: DiaryPipelineRun) throws {
        var archive = try snapshot()
        guard !archive.results.contains(where: { $0.id == result.id }) else {
            throw DiaryArchiveError.duplicateResult(result.id)
        }
        archive.results.append(result)
        if let index = archive.runs.firstIndex(where: { $0.id == run.id }) {
            archive.runs[index] = run
        } else {
            archive.runs.append(run)
        }
        archive.updatedAt = Date()
        try persist(archive)
    }

    /// Atomically publishes a deterministic result. A crash/reopen retry may
    /// complete the same run again, but cannot create or replace Diary content.
    func publishResultIdempotently(
        _ candidate: DiaryDayResult,
        completing run: DiaryPipelineRun
    ) throws -> DiaryDayResult {
        var archive = try snapshot()
        let saved: DiaryDayResult
        if let existing = archive.results.first(where: { $0.id == candidate.id }) {
            let normalized = candidate.replacingAcceptedAt(existing.acceptedAt)
            guard normalized == existing else {
                throw DiaryArchiveError.conflictingResult(candidate.id)
            }
            saved = existing
        } else {
            archive.results.append(candidate)
            saved = candidate
        }
        if let index = archive.runs.firstIndex(where: { $0.id == run.id }) {
            archive.runs[index] = run
        } else {
            archive.runs.append(run)
        }
        archive.updatedAt = Date()
        try persist(archive)
        return saved
    }

    func deleteResults(for day: LocalDay) throws -> Int {
        var archive = try snapshot()
        let originalResultCount = archive.results.count
        let originalRunCount = archive.runs.count
        archive.results.removeAll { $0.day == day }
        archive.runs.removeAll { $0.day == day }
        let removedResults = originalResultCount - archive.results.count
        let removedRuns = originalRunCount - archive.runs.count
        guard removedResults > 0 || removedRuns > 0 else { return 0 }
        archive.updatedAt = Date()
        try persist(archive)
        return removedResults
    }

    private func prepare() throws {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        var mutable = rootURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutable.setResourceValues(values)
    }

    private func persist(_ archive: DiaryArchiveSnapshot) throws {
        try encoder.encode(archive).write(to: archiveURL, options: .atomic)
    }
}

private extension DiaryDayResult {
    func replacingAcceptedAt(_ value: Date) -> DiaryDayResult {
        DiaryDayResult(
            id: id,
            day: day,
            revisionID: revisionID,
            pipelineVersion: pipelineVersion,
            state: state,
            moments: moments,
            chapters: chapters,
            ahas: ahas,
            acceptedAt: value,
            researchObservations: researchObservations,
            researchTrace: researchTrace,
            stagedObservations: stagedObservations,
            stagedTrace: stagedTrace
        )
    }
}
