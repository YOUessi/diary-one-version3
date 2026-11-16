import CryptoKit
import Foundation

/// Ledger-only compatibility evidence; deliberately does not retain hidden media
/// duplicates or claim to be a complete backup of the user's library.
struct RawAssetCompatibilityReceipt: Codable, Sendable {
    let contractVersion: Int
    let createdAt: Date
    let introducedSource: String
    let priorLedgerExisted: Bool
    let priorLedgerSHA256: String
    let priorLedgerData: Data
    let containsMediaBackup: Bool
    let legacyBinaryCanReadNewSource: Bool
}

struct RawAssetImportWorkspace: Sendable {
    let id: UUID
    let directory: URL
}

struct PreparedRawAsset: Sendable {
    let id: UUID
    let source: RawAssetSource
    let kind: RawMediaKind
    let importedAt: Date
    let capturedAt: Date
    let captureTimeTrust: CaptureTimeTrust
    let captureTimeZoneIdentifier: String
    let captureUTCOffsetMinutes: Int
    let captureTimeZoneSource: CaptureTimeZoneSource?
    let sourceAssetIdentifier: String?
    let location: RawAssetLocation?
    let localDay: LocalDay
    let durationSeconds: Double?
    let pixelWidth: Int?
    let pixelHeight: Int?
    let fileSizeBytes: Int64
    let contentSHA256: String
    let selectionOrder: Int
    let stagedFilename: String

    init(
        id: UUID,
        source: RawAssetSource,
        kind: RawMediaKind,
        importedAt: Date,
        capturedAt: Date,
        captureTimeTrust: CaptureTimeTrust,
        captureTimeZoneIdentifier: String,
        captureUTCOffsetMinutes: Int,
        captureTimeZoneSource: CaptureTimeZoneSource? = nil,
        sourceAssetIdentifier: String? = nil,
        location: RawAssetLocation? = nil,
        localDay: LocalDay,
        durationSeconds: Double?,
        pixelWidth: Int?,
        pixelHeight: Int?,
        fileSizeBytes: Int64,
        contentSHA256: String,
        selectionOrder: Int,
        stagedFilename: String
    ) {
        self.id = id
        self.source = source
        self.kind = kind
        self.importedAt = importedAt
        self.capturedAt = capturedAt
        self.captureTimeTrust = captureTimeTrust
        self.captureTimeZoneIdentifier = captureTimeZoneIdentifier
        self.captureUTCOffsetMinutes = captureUTCOffsetMinutes
        self.captureTimeZoneSource = captureTimeZoneSource
        self.sourceAssetIdentifier = sourceAssetIdentifier
        self.location = location
        self.localDay = localDay
        self.durationSeconds = durationSeconds
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.fileSizeBytes = fileSizeBytes
        self.contentSHA256 = contentSHA256
        self.selectionOrder = selectionOrder
        self.stagedFilename = stagedFilename
    }
}

enum RawAssetStoreError: LocalizedError {
    case unsupportedSchema(Int)
    case invalidStagedFilename(String)
    case missingStagedFile(String)
    case unsafeRelativePath(String)

    var errorDescription: String? {
        switch self {
        case let .unsupportedSchema(version):
            return "This media library uses an unsupported schema version (\(version))."
        case let .invalidStagedFilename(filename):
            return "The imported filename is not safe: \(filename)."
        case let .missingStagedFile(filename):
            return "An imported file disappeared before it could be saved: \(filename)."
        case let .unsafeRelativePath(path):
            return "The media library contains an unsafe path: \(path)."
        }
    }
}

actor FileRawAssetStore {
    private let rootURL: URL
    private let draftsURL: URL
    private let batchesURL: URL
    private let ledgerURL: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var didPrepare = false

    init(rootURL: URL) {
        self.rootURL = rootURL
        self.draftsURL = rootURL.appendingPathComponent("import-drafts", isDirectory: true)
        self.batchesURL = rootURL.appendingPathComponent("media-batches", isDirectory: true)
        self.ledgerURL = rootURL.appendingPathComponent("raw-asset-ledger.json")
        self.fileManager = FileManager()

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    static func live() throws -> FileRawAssetStore {
        let applicationSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return FileRawAssetStore(
            rootURL: applicationSupport
                .appendingPathComponent("DiaryOne", isDirectory: true)
                .appendingPathComponent("RawAssets", isDirectory: true)
        )
    }

    func prepare() throws {
        try createDirectory(rootURL)
        try createDirectory(draftsURL)
        try createDirectory(batchesURL)
        excludeFromBackup(rootURL)
        if !didPrepare {
            try cleanupInterruptedImports()
            didPrepare = true
        }
    }

    func snapshot() throws -> RawAssetLedgerSnapshot {
        try prepare()
        guard fileManager.fileExists(atPath: ledgerURL.path) else {
            return .empty
        }
        let data = try Data(contentsOf: ledgerURL)
        var snapshot = try decoder.decode(RawAssetLedgerSnapshot.self, from: data)
        switch snapshot.schemaVersion {
        case RawAssetLedgerSnapshot.currentSchemaVersion:
            return snapshot
        case 1:
            // Schema V2 adds optional provenance only. Persist the upgraded envelope
            // without changing any accepted capture time, local day, path or hash.
            snapshot.schemaVersion = RawAssetLedgerSnapshot.currentSchemaVersion
            try persist(snapshot)
            return snapshot
        default:
            throw RawAssetStoreError.unsupportedSchema(snapshot.schemaVersion)
        }
    }

    func beginImport() throws -> RawAssetImportWorkspace {
        try prepare()
        let id = UUID()
        let directory = draftsURL.appendingPathComponent(id.uuidString, isDirectory: true)
        try createDirectory(directory)
        return RawAssetImportWorkspace(id: id, directory: directory)
    }

    func cancelImport(_ workspace: RawAssetImportWorkspace) {
        guard isDirectChild(workspace.directory, of: draftsURL) else { return }
        try? fileManager.removeItem(at: workspace.directory)
    }

    func commitImport(
        _ preparedAssets: [PreparedRawAsset],
        from workspace: RawAssetImportWorkspace
    ) throws -> RawAssetImportReceipt {
        // The caller can be cancelled while waiting to enter this actor.
        try Task.checkCancellation()
        guard isDirectChild(workspace.directory, of: draftsURL) else {
            throw RawAssetStoreError.unsafeRelativePath(workspace.directory.path)
        }

        var ledger = try snapshot()
        var knownHashes = Set(ledger.assets.map(\.contentSHA256))
        var accepted: [PreparedRawAsset] = []
        var duplicateCount = 0

        for prepared in preparedAssets {
            guard isSafeFilename(prepared.stagedFilename) else {
                throw RawAssetStoreError.invalidStagedFilename(prepared.stagedFilename)
            }
            let stagedURL = workspace.directory.appendingPathComponent(prepared.stagedFilename)
            guard fileManager.fileExists(atPath: stagedURL.path) else {
                throw RawAssetStoreError.missingStagedFile(prepared.stagedFilename)
            }
            if knownHashes.insert(prepared.contentSHA256).inserted {
                accepted.append(prepared)
            } else {
                duplicateCount += 1
                try? fileManager.removeItem(at: stagedURL)
            }
        }

        guard !accepted.isEmpty else {
            cancelImport(workspace)
            return RawAssetImportReceipt(importedAssets: [], duplicateCount: duplicateCount)
        }

        try Task.checkCancellation()
        if accepted.contains(where: { $0.source == .localFileTest }) {
            // Must succeed before the transaction changes the accepted ledger or
            // moves imported media. An older binary cannot read LOCAL_FILE_TEST.
            try saveLocalFileCompatibilityReceipt(ledger: ledger, transactionID: workspace.id)
        }

        let committedDirectory = batchesURL.appendingPathComponent(workspace.id.uuidString, isDirectory: true)
        guard !fileManager.fileExists(atPath: committedDirectory.path) else {
            throw CocoaError(.fileWriteFileExists)
        }

        // Final cancellation boundary. Once the media move starts, finish the
        // atomic ledger transaction and report its real receipt, not cancellation.
        try Task.checkCancellation()
        try fileManager.moveItem(at: workspace.directory, to: committedDirectory)
        let relativeRoot = "media-batches/\(workspace.id.uuidString)"
        let imported = accepted.map { prepared in
            RawAsset(
                id: prepared.id,
                source: prepared.source,
                kind: prepared.kind,
                importedAt: prepared.importedAt,
                capturedAt: prepared.capturedAt,
                captureTimeTrust: prepared.captureTimeTrust,
                captureTimeZoneIdentifier: prepared.captureTimeZoneIdentifier,
                captureUTCOffsetMinutes: prepared.captureUTCOffsetMinutes,
                captureTimeZoneSource: prepared.captureTimeZoneSource,
                sourceAssetIdentifier: prepared.sourceAssetIdentifier,
                location: prepared.location,
                localDay: prepared.localDay,
                durationSeconds: prepared.durationSeconds,
                pixelWidth: prepared.pixelWidth,
                pixelHeight: prepared.pixelHeight,
                fileSizeBytes: prepared.fileSizeBytes,
                contentSHA256: prepared.contentSHA256,
                selectionOrder: prepared.selectionOrder,
                relativeMediaPath: "\(relativeRoot)/\(prepared.stagedFilename)"
            )
        }

        ledger.assets.append(contentsOf: imported)
        ledger.assets.sort {
            if $0.capturedAt != $1.capturedAt { return $0.capturedAt < $1.capturedAt }
            if $0.importedAt != $1.importedAt { return $0.importedAt < $1.importedAt }
            return $0.selectionOrder < $1.selectionOrder
        }
        ledger.updatedAt = Date()

        do {
            try persist(ledger)
        } catch {
            try? fileManager.moveItem(at: committedDirectory, to: workspace.directory)
            throw error
        }

        return RawAssetImportReceipt(importedAssets: imported, duplicateCount: duplicateCount)
    }

    /// APP081: explicit ID lookup and verified local staging for isolated research.
    /// The caller supplies a private draft destination, never an upload destination.
    func stageResearchOriginal(id: UUID, destination: URL, byteLimit: Int) throws -> RawAsset {
        let ledger = try snapshot()
        let matches = ledger.assets.filter { $0.id == id }
        guard matches.count == 1, let asset = matches.first, asset.source == .photoLibraryTest else {
            throw ResearchAdmissionError.invalid("research source must be an explicitly imported library asset")
        }
        try ResearchEvidenceIO.copyOriginal(root: rootURL.resolvingSymlinksInPath(),
            relativePath: asset.relativeMediaPath, destination: destination,
            expectedBytes: asset.fileSizeBytes, expectedSHA256: asset.contentSHA256, limit: byteLimit)
        return asset
    }

    func mediaURL(for asset: RawAsset) throws -> URL {
        let candidate = rootURL.appendingPathComponent(asset.relativeMediaPath).standardizedFileURL
        let rootPath = rootURL.standardizedFileURL.path + "/"
        guard candidate.path.hasPrefix(rootPath) else {
            throw RawAssetStoreError.unsafeRelativePath(asset.relativeMediaPath)
        }
        return candidate
    }

    func deleteAssets(for day: LocalDay) throws -> Int {
        var ledger = try snapshot()
        let removed = ledger.assets.filter { $0.localDay == day }
        guard !removed.isEmpty else { return 0 }

        ledger.assets.removeAll { $0.localDay == day }
        ledger.updatedAt = Date()
        try persist(ledger)

        for asset in removed {
            if let url = try? mediaURL(for: asset) {
                try? fileManager.removeItem(at: url)
            }
        }
        removeEmptyBatchDirectories()
        return removed.count
    }

    private func persist(_ snapshot: RawAssetLedgerSnapshot) throws {
        let data = try encoder.encode(snapshot)
        try data.write(to: ledgerURL, options: .atomic)
    }

    private func saveLocalFileCompatibilityReceipt(ledger: RawAssetLedgerSnapshot, transactionID: UUID) throws {
        let existed = fileManager.fileExists(atPath: ledgerURL.path)
        let priorData = existed ? try Data(contentsOf: ledgerURL) : try encoder.encode(ledger)
        let receipt = RawAssetCompatibilityReceipt(
            contractVersion: 1, createdAt: Date(), introducedSource: RawAssetSource.localFileTest.rawValue,
            priorLedgerExisted: existed,
            priorLedgerSHA256: SHA256.hash(data: priorData).map { String(format: "%02x", $0) }.joined(),
            priorLedgerData: priorData, containsMediaBackup: false, legacyBinaryCanReadNewSource: false
        )
        let directory = rootURL.appendingPathComponent("compatibility-receipts", isDirectory: true)
        try createDirectory(directory)
        excludeFromBackup(directory)
        let destination = directory.appendingPathComponent("APP116-\(transactionID.uuidString).json")
        try encoder.encode(receipt).write(to: destination, options: .atomic)
    }

    private func cleanupInterruptedImports() throws {
        let children = try fileManager.contentsOfDirectory(
            at: draftsURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        for child in children where isDirectChild(child, of: draftsURL) {
            try? fileManager.removeItem(at: child)
        }
    }

    private func removeEmptyBatchDirectories() {
        guard let batches = try? fileManager.contentsOfDirectory(
            at: batchesURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }
        for batch in batches {
            guard let contents = try? fileManager.contentsOfDirectory(atPath: batch.path), contents.isEmpty else {
                continue
            }
            try? fileManager.removeItem(at: batch)
        }
    }

    private func createDirectory(_ url: URL) throws {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    }

    private func excludeFromBackup(_ url: URL) {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    private func isDirectChild(_ child: URL, of parent: URL) -> Bool {
        child.standardizedFileURL.deletingLastPathComponent() == parent.standardizedFileURL
    }

    private func isSafeFilename(_ filename: String) -> Bool {
        !filename.isEmpty
            && filename != "."
            && filename != ".."
            && !filename.contains("/")
            && !filename.contains("\\")
    }
}
