import Foundation
import Observation
import PhotosUI
import SwiftUI

struct AppAlert: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
}

enum MaterialImportOutcome: Equatable {
    case imported(RawAssetImportReceipt)
    case cancelled
    case failed
}

@MainActor
@Observable
final class DiaryOneAppModel {
    private let rawAssetStore: FileRawAssetStore
    private let diaryArchive: FileDiaryArchive
    private let photoImporter: PhotoLibraryImportService
    private let evidenceBuilder: AppLibraryEvidenceBuilder
    private let localPreviewPipeline: LocalInteractionPreviewPipeline
    private let x02Client: X02StagedPipelineClient
    private let preferences: UserDefaults
    private var hasStarted = false

    var rawAssets: [RawAsset] = []
    var results: [DiaryDayResult] = []
    var runs: [DiaryPipelineRun] = []
    var mediaURLs: [UUID: URL] = [:]
    var isLoading = true
    var importProgress: RawAssetImportProgress?
    var lastImportOutcome: MaterialImportOutcome?
    var evidenceProgress: EvidenceBuildProgress?
    var activeProcessingDay: LocalDay?
    var alert: AppAlert?
    var notice: String?
    var x02Health: X02HealthStatus?
    var isCheckingX02 = false
    var productDataRevision = 0

    var pipelineMode: MemoryPipelineMode {
        didSet {
            preferences.set(pipelineMode.rawValue, forKey: PreferenceKey.pipelineMode)
        }
    }

    var x02ServerURL: String {
        didSet {
            if oldValue != x02ServerURL {
                x02Health = nil
                preferences.set(x02ServerURL, forKey: PreferenceKey.x02ServerURL)
            }
        }
    }

    // Intentionally session-only. Research bearer tokens never enter UserDefaults.
    var x02BearerToken = "" {
        didSet {
            if oldValue != x02BearerToken { x02Health = nil }
        }
    }

    init(
        rawAssetStore: FileRawAssetStore,
        diaryArchive: FileDiaryArchive,
        evidenceBuilder: AppLibraryEvidenceBuilder,
        preferences: UserDefaults = .standard
    ) {
        self.rawAssetStore = rawAssetStore
        self.diaryArchive = diaryArchive
        self.evidenceBuilder = evidenceBuilder
        self.photoImporter = PhotoLibraryImportService()
        self.localPreviewPipeline = LocalInteractionPreviewPipeline()
        self.x02Client = X02StagedPipelineClient()
        self.preferences = preferences
        let restoredMode = MemoryPipelineMode(
            rawValue: preferences.string(forKey: PreferenceKey.pipelineMode) ?? ""
        ) ?? .localInteractionPreview
        self.pipelineMode = [.x01Research, .x02StagedPreview].contains(restoredMode) ? .cloudJobR2 : restoredMode
        self.x02ServerURL = preferences.string(forKey: PreferenceKey.x02ServerURL)
            ?? preferences.string(forKey: PreferenceKey.historicalX01ServerURL)
            ?? ""
    }

    static func live(
        storageNamespace: String = "DiaryOne",
        preferencesSuiteName: String? = nil
    ) -> DiaryOneAppModel {
        let isUITesting = ProcessInfo.processInfo.arguments.contains("-ui-testing")
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: storageNamespace)
        let rawStore = FileRawAssetStore(
            rootURL: base.appendingPathComponent("RawAssets", isDirectory: true)
        )
        let archive = FileDiaryArchive(
            rootURL: base.appendingPathComponent("DiaryArchive", isDirectory: true)
        )
        let evidence = AppLibraryEvidenceBuilder(
            archiveRoot: base.appendingPathComponent("EvidenceRuns", isDirectory: true),
            rawAssetStore: rawStore
        )
        let preferences: UserDefaults
        if isUITesting {
            preferences = UserDefaults(suiteName: "com.nexleap.diaryone.ui-tests") ?? .standard
        } else if let preferencesSuiteName {
            preferences = UserDefaults(suiteName: preferencesSuiteName) ?? .standard
        } else {
            preferences = .standard
        }
        return DiaryOneAppModel(
            rawAssetStore: rawStore,
            diaryArchive: archive,
            evidenceBuilder: evidence,
            preferences: preferences
        )
    }

    var daySummaries: [DayAssetSummary] {
        Dictionary(grouping: rawAssets, by: \.localDay)
            .map { day, assets in
                DayAssetSummary(
                    day: day,
                    assets: assets.sorted {
                        if $0.capturedAt != $1.capturedAt { return $0.capturedAt < $1.capturedAt }
                        return $0.selectionOrder < $1.selectionOrder
                    }
                )
            }
            .sorted { $0.day > $1.day }
    }

    var latestDay: LocalDay? {
        daySummaries.first?.day
    }

    var latestResult: DiaryDayResult? {
        results.max { $0.acceptedAt < $1.acceptedAt }
    }

    var isImporting: Bool { importProgress != nil }
    var isProcessing: Bool { activeProcessingDay != nil }

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        await reload()
    }

    func reload() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let rawSnapshot = rawAssetStore.snapshot()
            async let diarySnapshot = diaryArchive.snapshot()
            let (raw, diary) = try await (rawSnapshot, diarySnapshot)
            rawAssets = raw.assets
            results = diary.results.enumerated().sorted { left, right in
                if left.element.acceptedAt != right.element.acceptedAt {
                    return left.element.acceptedAt > right.element.acceptedAt
                }
                // Use the immutable archive's append order for second-resolution ties.
                return left.offset > right.offset
            }.map(\.element)
            runs = diary.runs.sorted { $0.updatedAt > $1.updatedAt }
            var resolved: [UUID: URL] = [:]
            for asset in raw.assets {
                resolved[asset.id] = try await rawAssetStore.mediaURL(for: asset)
            }
            mediaURLs = resolved
            productDataRevision &+= 1
        } catch {
            present(error, title: "Couldn’t open Diary One")
        }
    }

    func importPhotos(_ items: [PhotosPickerItem]) async {
        guard !isImporting, !isProcessing else { return }
        importProgress = .idle
        lastImportOutcome = nil
        defer { importProgress = nil }
        do {
            let receipt = try await photoImporter.importItems(
                items,
                into: rawAssetStore
            ) { [self] update in
                await setImportProgress(update)
            }
            lastImportOutcome = .imported(receipt)
            await reload()
            if let newest = receipt.affectedDays.last {
                notice = importNotice(receipt)
                if receipt.importedAssets.contains(where: { $0.localDay == newest }) {
                    activeProcessingDay = nil
                }
            } else {
                notice = importNotice(receipt)
            }
        } catch is CancellationError {
            lastImportOutcome = .cancelled
            notice = "Import cancelled. Nothing partial was saved."
        } catch {
            lastImportOutcome = .failed
            present(error, title: "Import didn’t finish")
        }
    }

    /// Local-only Files import. In particular, a restored cloud mode is not an
    /// instruction to submit, generate or upload the newly selected files.
    func importFiles(_ urls: [URL]) async {
        guard !isImporting, !isProcessing else { return }
        importProgress = .idle
        lastImportOutcome = nil
        defer { importProgress = nil }
        do {
            let receipt = try await photoImporter.importFiles(urls, into: rawAssetStore) { [self] update in
                await setImportProgress(update)
            }
            lastImportOutcome = .imported(receipt)
            await reload()
            notice = importNotice(receipt)
        } catch is CancellationError {
            lastImportOutcome = .cancelled
            notice = "Import cancelled. Nothing partial was saved."
        } catch {
            lastImportOutcome = .failed
            present(error, title: "Import didn’t finish")
        }
    }

    func generateMemory(for day: LocalDay) async {
        guard !isImporting, !isProcessing else { return }
        let assets = rawAssets.filter { $0.localDay == day }
        guard !assets.isEmpty else {
            alert = AppAlert(title: "No media for this day", message: "Import photos or videos first.")
            return
        }
        let selectedMode = pipelineMode
        let x02ConfigurationSnapshot: X02ServerConfiguration?
        do {
            x02ConfigurationSnapshot = selectedMode == .x02StagedPreview ? try x02Configuration() : nil
        } catch {
            present(error, title: "X02 configuration is incomplete")
            return
        }

        let runID = UUID()
        var run = DiaryPipelineRun(
            id: runID,
            day: day,
            mode: selectedMode,
            startedAt: Date(),
            updatedAt: Date(),
            phase: .preparingEvidence,
            evidenceBundleID: nil,
            remoteJobID: nil,
            resultID: nil,
            errorMessage: nil
        )
        activeProcessingDay = day
        evidenceProgress = .idle
        await persist(run)

        do {
            let bundle = try await evidenceBuilder.build(day: day, assets: assets) { [self] update in
                await setEvidenceProgress(update)
            }
            run.evidenceBundleID = bundle.id
            run.phase = selectedMode == .x02StagedPreview ? .uploading : .processing
            run.updatedAt = Date()
            await persist(run)

            let result: DiaryDayResult
            switch selectedMode {
            case .localInteractionPreview:
                result = try await localPreviewPipeline.process(
                    day: day,
                    assets: assets,
                    evidenceBundle: bundle
                )
            case .x02StagedPreview:
                guard let configuration = x02ConfigurationSnapshot else {
                    throw X02StagedClientError.invalidServerURL
                }
                let health = try await x02Client.health(configuration: configuration)
                x02Health = health
                guard health.modelReady else { throw X02StagedClientError.modelNotReady }
                run.phase = .processing
                run.updatedAt = Date()
                await persist(run)
                result = try await x02Client.process(
                    bundle: bundle,
                    rawAssets: assets,
                    configuration: configuration,
                    verifiedHealth: health
                )
            case .cloudJobR2:
                throw InternalCloudJobError.confirmationRequired
            case .x01Research:
                throw X02StagedClientError.invalidResult(
                    "X01 is retained only for historical archive compatibility. Select X02 for new staged runs."
                )
            }

            run.phase = .ready
            run.resultID = result.id
            run.remoteJobID = result.stagedTrace?.runID ?? result.researchTrace?.requestID
            run.updatedAt = Date()
            try await diaryArchive.appendResult(result, completing: run)
            evidenceProgress = nil
            activeProcessingDay = nil
            await reload()
            notice = selectedMode == .x02StagedPreview
                ? "X02 staged result admitted and saved. S13 remains not executed."
                : "Interaction preview created. Algorithm quality is not scored in this mode."
        } catch is CancellationError {
            run.phase = .failed
            run.updatedAt = Date()
            run.errorMessage = "Cancelled"
            await persist(run)
            evidenceProgress = nil
            activeProcessingDay = nil
            notice = "Processing cancelled. Imported originals were preserved."
        } catch {
            run.phase = .failed
            run.updatedAt = Date()
            run.errorMessage = error.localizedDescription
            await persist(run)
            evidenceProgress = nil
            activeProcessingDay = nil
            present(error, title: "Memory wasn’t created")
        }
    }

    func checkX02() async {
        guard !isCheckingX02 else { return }
        isCheckingX02 = true
        x02Health = nil
        defer { isCheckingX02 = false }
        do {
            let status = try await x02Client.health(configuration: x02Configuration())
            x02Health = status
            if !status.modelReady {
                alert = AppAlert(title: "Server reached", message: status.summary)
            }
        } catch {
            present(error, title: "X02 check failed")
        }
    }

    func deleteDay(_ day: LocalDay) async {
        guard !isImporting, !isProcessing else { return }
        do {
            let evidenceCount = try await evidenceBuilder.deleteEvidence(for: day)
            _ = try await diaryArchive.deleteResults(for: day)
            let assetCount = try await rawAssetStore.deleteAssets(for: day)
            await reload()
            notice = "Removed \(assetCount) imported items, \(evidenceCount) evidence bundles, and this day’s processing records."
        } catch {
            present(error, title: "Couldn’t remove this day")
        }
    }

    func summary(for day: LocalDay) -> DayAssetSummary? {
        daySummaries.first { $0.day == day }
    }

    func latestResult(for day: LocalDay) -> DiaryDayResult? {
        results
            .filter { $0.day == day }
            .max { $0.acceptedAt < $1.acceptedAt }
    }

    func latestRun(for day: LocalDay) -> DiaryPipelineRun? {
        runs
            .filter { $0.day == day }
            .max { $0.updatedAt < $1.updatedAt }
    }

    func dismissNotice() {
        notice = nil
    }

    private func persist(_ run: DiaryPipelineRun) async {
        do {
            try await diaryArchive.upsertRun(run)
            if let index = runs.firstIndex(where: { $0.id == run.id }) {
                runs[index] = run
            } else {
                runs.insert(run, at: 0)
            }
        } catch {
            // The active operation may still finish, but the missing trace is surfaced.
            present(error, title: "Processing trace wasn’t saved")
        }
    }

    private func setImportProgress(_ update: RawAssetImportProgress) {
        importProgress = update
    }

    private func setEvidenceProgress(_ update: EvidenceBuildProgress) {
        evidenceProgress = update
    }

    private func x02Configuration() throws -> X02ServerConfiguration {
        let trimmed = x02ServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), !trimmed.isEmpty else {
            throw X02StagedClientError.invalidServerURL
        }
        return X02ServerConfiguration(serverURL: url, bearerToken: x02BearerToken)
    }

    private func importNotice(_ receipt: RawAssetImportReceipt) -> String {
        let imported = receipt.importedAssets.count
        if receipt.duplicateCount > 0 {
            return "Imported \(imported) items; skipped \(receipt.duplicateCount) exact duplicate\(receipt.duplicateCount == 1 ? "" : "s")."
        }
        return "Imported \(imported) item\(imported == 1 ? "" : "s") into the day ledger."
    }

    private func present(_ error: Error, title: String) {
        alert = AppAlert(title: title, message: error.localizedDescription)
    }

    private enum PreferenceKey {
        static let pipelineMode = "pipeline-mode"
        static let x02ServerURL = "x02-server-url"
        static let historicalX01ServerURL = "x01-server-url"
    }
}
