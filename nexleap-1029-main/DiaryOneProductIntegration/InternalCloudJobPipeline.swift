import Foundation

enum InternalCloudJobError: LocalizedError, Equatable {
    case noImportedMedia
    case mixedOrUnsupportedSources
    case invalidPackageIdentity
    case missingRun
    case ambiguousRun
    case missingReceipt
    case missingResult
    case confirmationRequired

    var errorDescription: String? {
        switch self {
        case .noImportedMedia:
            "No imported media is available for this day."
        case .mixedOrUnsupportedSources:
            "This cloud test only accepts one day of explicitly imported Photos-library media."
        case .invalidPackageIdentity:
            "The prepared evidence package identity is invalid."
        case .missingRun:
            "The original local cloud run could not be found."
        case .ambiguousRun:
            "More than one local run claims the same evidence package."
        case .missingReceipt:
            "The original evidence receipt could not be reopened."
        case .missingResult:
            "The admitted cloud result could not be reopened."
        case .confirmationRequired:
            "Cloud Job R2 must start from the Internal day-specific upload confirmation."
        }
    }
}

/// Non-secret identity pinned by the App and mirrored by the single-device
/// Internal staging service. Changing any field requires a superseding checkpoint.
struct InternalCloudJobIdentity: Equatable, Sendable {
    let contractID: String
    let principalID: String
    let serviceScopeID: String
    let processingProfileID: String
    let algorithmSourceSHA256: String
    let resultSchemaSHA256: String
    let profileMaxResultBytes: Int
    let expectedProvider: String
    let expectedModel: String

    static let r2V163Staging = InternalCloudJobIdentity(
        contractID: JobServiceValidation.contractV02,
        principalID: "diary-one-owner-device-001",
        serviceScopeID: "diary-one-staging-r2-v163",
        // APP-CLOUD-005: new jobs only. Persisted claims retain their original
        // identity and fail closed; changing this default never migrates them.
        processingProfileID: "r2_v163_qwen3_vl_flash_20260122_prompt_json_v2",
        algorithmSourceSHA256: ResearchAlgorithmRevision.r2.sourceSHA256,
        resultSchemaSHA256: ResearchAlgorithmRevision.r2.outputSHA256,
        profileMaxResultBytes: 1_048_576,
        expectedProvider: "alibaba_model_studio",
        expectedModel: "qwen3-vl-flash-2026-01-22"
    )

    func authorization(origin: URL) throws -> JobServiceAuthorization {
        try JobServiceAuthorization(
            authorizedOrigin: origin,
            contractID: contractID,
            principalID: principalID,
            serviceScopeID: serviceScopeID,
            algorithmSourceSHA256: algorithmSourceSHA256,
            processingProfileID: processingProfileID,
            resultSchemaSHA256: resultSchemaSHA256,
            profileMaxResultBytes: profileMaxResultBytes
        )
    }
}

struct InternalCloudUploadSummary: Equatable, Sendable {
    let day: LocalDay
    let photoCount: Int
    let videoCount: Int
    let importedItemCount: Int
    let importedBytes: Int64
    let evidenceBytes: Int
}

/// Memory-only capability. Constructing it reads imported local copies and
/// creates generated evidence, but grants no network or submission authority.
struct InternalCloudUploadDraft: Sendable {
    let summary: InternalCloudUploadSummary
    let package: ResearchEvidencePackage
    let selectedIDs: [UUID]
    let run: DiaryPipelineRun
}

enum InternalCloudJobStage: Equatable, Sendable {
    case queued
    case processing
    case needsReconciliation
    case completed
    case blocked
    case failed
}

struct InternalCloudJobSnapshot: Equatable, Sendable {
    let manifestSHA256: String
    let day: LocalDay
    let runID: UUID
    let jobID: UUID?
    let stage: InternalCloudJobStage
}

/// Internal-only composition of the previously accepted R2 package, Job v0.2,
/// recovery, admission and Diary publication boundaries. There is deliberately
/// no retrying submit API: prepare is local, submitOnce is the only POST path,
/// and every later operation reopens the original journal identity.
actor InternalCloudJobPipeline {
    private let rawAssetStore: FileRawAssetStore
    private let diaryArchive: FileDiaryArchive
    private let builder: ResearchEvidencePackageBuilder
    private let journal: FileJobRecoveryStore
    private let receiptStore: FileResearchEvidenceReceiptStore
    private let resultStore: FileResearchAttemptStore
    private let coordinator: JobRecoveryCoordinator
    private let publisher: ResearchDiaryPublisher
    private let client: JobServiceClient
    private let now: @Sendable () -> Date

    init(
        baseURL: URL,
        rawAssetStore: FileRawAssetStore,
        diaryArchive: FileDiaryArchive,
        profile: InternalCloudConnectionProfile,
        identity: InternalCloudJobIdentity,
        transport: ResearchHTTPTransport,
        now: @escaping @Sendable () -> Date = { Date() },
        makeClientAttemptID: @escaping @Sendable () -> UUID = { UUID() }
    ) throws {
        let adapter = try X02V041ResearchAdapter(revision: .r2)
        let journal = FileJobRecoveryStore(baseURL: baseURL)
        let receipts = FileResearchEvidenceReceiptStore(baseURL: baseURL)
        let results = FileResearchAttemptStore(baseURL: baseURL, adapter: adapter)
        let client = JobServiceClient(
            config: try profile.serviceConfiguration(),
            authorization: try identity.authorization(origin: profile.endpoint),
            transport: transport
        )
        self.rawAssetStore = rawAssetStore
        self.diaryArchive = diaryArchive
        self.builder = ResearchEvidencePackageBuilder(baseURL: baseURL, store: rawAssetStore, revision: .r2)
        self.journal = journal
        self.receiptStore = receipts
        self.resultStore = results
        self.client = client
        self.coordinator = JobRecoveryCoordinator(
            client: client,
            journal: journal,
            legacyDispatches: FileResearchDispatchStore(baseURL: baseURL),
            results: results,
            adapter: adapter,
            expectedProvider: identity.expectedProvider,
            expectedModel: identity.expectedModel,
            evidenceReceipts: receipts,
            makeClientAttemptID: makeClientAttemptID
        )
        self.publisher = ResearchDiaryPublisher(rawAssetStore: rawAssetStore, diaryArchive: diaryArchive, now: now)
        self.now = now
    }

    static func live(
        storageNamespace: String,
        profile: InternalCloudConnectionProfile,
        identity: InternalCloudJobIdentity = .r2V163Staging
    ) throws -> InternalCloudJobPipeline {
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: storageNamespace)
        return try InternalCloudJobPipeline(
            baseURL: base,
            rawAssetStore: FileRawAssetStore(rootURL: base.appendingPathComponent("RawAssets", isDirectory: true)),
            diaryArchive: FileDiaryArchive(rootURL: base.appendingPathComponent("DiaryArchive", isDirectory: true)),
            profile: profile,
            identity: identity,
            transport: try profile.transport()
        )
    }

    /// Authenticated no-media identity and limit check. It never creates a body.
    func checkService() async throws {
        _ = try await client.preflight()
    }

    /// Builds generated R2 evidence only. No request can be emitted here.
    func prepare(day: LocalDay) async throws -> InternalCloudUploadDraft {
        let ledger = try await rawAssetStore.snapshot()
        let assets = ledger.assets.filter { $0.localDay == day }.sorted {
            if $0.capturedAt != $1.capturedAt { return $0.capturedAt < $1.capturedAt }
            return $0.selectionOrder < $1.selectionOrder
        }
        guard !assets.isEmpty else { throw InternalCloudJobError.noImportedMedia }
        guard assets.allSatisfy({ $0.source == .photoLibraryTest && $0.localDay == day }) else {
            throw InternalCloudJobError.mixedOrUnsupportedSources
        }
        let selectedIDs = assets.map(\.id)
        let package = try await builder.build(selectedIDs: selectedIDs)
        let payload = try await package.checkedPayload(selectedIDs: selectedIDs, store: rawAssetStore)
        guard let packageID = UUID(uuidString: package.directory.lastPathComponent),
              packageID.uuidString == package.directory.lastPathComponent else {
            throw InternalCloudJobError.invalidPackageIdentity
        }
        let timestamp = now()
        let run = DiaryPipelineRun(
            id: UUID(),
            day: day,
            mode: .cloudJobR2,
            startedAt: timestamp,
            updatedAt: timestamp,
            phase: .preparingEvidence,
            evidenceBundleID: packageID,
            remoteJobID: nil,
            resultID: nil,
            errorMessage: nil
        )
        return InternalCloudUploadDraft(
            summary: .init(
                day: day,
                photoCount: assets.filter { $0.kind == .photo }.count,
                videoCount: assets.filter { $0.kind == .video }.count,
                importedItemCount: assets.count,
                importedBytes: assets.reduce(0) { $0 + $1.fileSizeBytes },
                evidenceBytes: payload.totalBytes
            ),
            package: package,
            selectedIDs: selectedIDs,
            run: run
        )
    }

    /// The sole new-job path. Callers must obtain current owner confirmation for
    /// this exact draft before invoking it. Any uncertain response keeps the claim.
    func submitOnce(_ draft: InternalCloudUploadDraft) async throws -> InternalCloudJobSnapshot {
        var run = draft.run
        run.phase = .uploading
        run.updatedAt = now()
        try await diaryArchive.upsertRun(run)
        let record: JobRecoveryRecord
        do {
            record = try await coordinator.submitOnce(
                package: draft.package,
                selectedIDs: draft.selectedIDs,
                library: rawAssetStore
            )
        } catch ResearchTransportError.outcomeUnconfirmed {
            run.phase = .delayed
            run.updatedAt = now()
            run.errorMessage = "Submission outcome is unconfirmed. Reconcile this same attempt; do not submit again."
            try await diaryArchive.upsertRun(run)
            throw ResearchTransportError.outcomeUnconfirmed
        } catch ResearchTransportError.alreadySubmitted {
            run.phase = .delayed
            run.updatedAt = now()
            run.errorMessage = "This evidence already has an original claim. Resume it; do not submit again."
            try await diaryArchive.upsertRun(run)
            throw ResearchTransportError.alreadySubmitted
        } catch {
            run.phase = .failed
            run.updatedAt = now()
            run.errorMessage = "Cloud preflight or local admission failed before a confirmed new job."
            try await diaryArchive.upsertRun(run)
            throw error
        }
        do {
            return try await apply(record: record, existingRun: run)
        } catch {
            // A validated submit response already crossed the boundary. Any later
            // local failure must preserve the original claim and recover by GET.
            run.phase = .delayed
            run.updatedAt = now()
            run.remoteJobID = record.latestJob?.jobID.uuidString.lowercased()
                ?? record.latestAttempt?.jobID?.uuidString.lowercased()
            run.errorMessage = "The original cloud job is saved and must be resumed. Do not submit again."
            try await diaryArchive.upsertRun(run)
            throw error
        }
    }

    /// GET-only reconciliation of one durable attempt. It may receive and publish
    /// a completed result, but can never create a replacement attempt or POST job.
    func reconcile(manifestSHA256: String) async throws -> InternalCloudJobSnapshot {
        let record = try await coordinator.recoverPersisted(manifestSHA256: manifestSHA256)
        return try await apply(record: record, existingRun: nil)
    }

    /// Local inventory only. Already-published results are excluded so opening
    /// Internal tools does not repeatedly query historical cloud jobs.
    func manifestSHA256sRequiringRecovery() async throws -> [String] {
        let hashes = try await journal.listManifestSHA256s()
        let archive = try await diaryArchive.snapshot()
        var pending: [String] = []
        for hash in hashes {
            guard let record = try await journal.load(manifestSHA256: hash) else {
                throw ResearchAdmissionError.inaccessible
            }
            if let savedResultID = record.savedResultID,
               archive.results.contains(where: { $0.id == "r2-" + savedResultID }) {
                continue
            }
            pending.append(hash)
        }
        return pending
    }

    private func apply(
        record: JobRecoveryRecord,
        existingRun: DiaryPipelineRun?
    ) async throws -> InternalCloudJobSnapshot {
        let receipt = try await requiredReceipt(record.context.manifestSHA256)
        var run: DiaryPipelineRun
        if let existingRun {
            run = existingRun
        } else {
            run = try await requiredRun(packageID: receipt.packageID)
        }

        if let savedResultID = record.savedResultID {
            return try await publish(
                savedResultID: savedResultID,
                receipt: receipt,
                run: run,
                manifestSHA256: record.context.manifestSHA256,
                jobID: record.latestJob?.jobID
            )
        }
        if record.canReceiveResult {
            let received = try await coordinator.receivePersistedResult(
                manifestSHA256: record.context.manifestSHA256,
                library: rawAssetStore
            )
            guard let savedResultID = received.savedResultID else { throw InternalCloudJobError.missingResult }
            return try await publish(
                savedResultID: savedResultID,
                receipt: receipt,
                run: run,
                manifestSHA256: record.context.manifestSHA256,
                jobID: received.latestJob?.jobID
            )
        }

        let stage: InternalCloudJobStage
        switch record.latestJob?.state {
        case "QUEUED":
            run.phase = .queued
            stage = .queued
        case "RUNNING":
            run.phase = .processing
            stage = .processing
        case "RECONCILIATION_REQUIRED":
            run.phase = .delayed
            run.errorMessage = "The original job requires reconciliation. No new submission is allowed."
            stage = .needsReconciliation
        case "FAILED", "CANCELLED":
            run.phase = .failed
            run.errorMessage = "The original cloud job ended without a publishable result."
            stage = .failed
        case "COMPLETED":
            run.phase = .delayed
            run.errorMessage = "The completed result is not yet safely receivable."
            stage = .needsReconciliation
        default:
            if ["REJECTED", "CANCELLED"].contains(record.latestAttempt?.admissionState) {
                run.phase = .failed
                run.errorMessage = "The original cloud attempt was not admitted."
                stage = .failed
            } else {
                run.phase = .delayed
                run.errorMessage = "The original attempt is awaiting reconciliation."
                stage = .needsReconciliation
            }
        }
        run.remoteJobID = record.latestJob?.jobID.uuidString.lowercased()
            ?? record.latestAttempt?.jobID?.uuidString.lowercased()
        run.updatedAt = now()
        try await diaryArchive.upsertRun(run)
        return snapshot(record: record, receipt: receipt, run: run, stage: stage)
    }

    private func publish(
        savedResultID: String,
        receipt: ResearchEvidenceReceipt,
        run: DiaryPipelineRun,
        manifestSHA256: String,
        jobID: UUID?
    ) async throws -> InternalCloudJobSnapshot {
        guard let attempt = try await resultStore.load(id: savedResultID) else {
            throw InternalCloudJobError.missingResult
        }
        let result = try await publisher.publish(attempt, receipt: receipt, completing: run)
        return InternalCloudJobSnapshot(
            manifestSHA256: manifestSHA256,
            day: receipt.sourceSnapshots[0].localDay,
            runID: run.id,
            jobID: jobID,
            stage: result.state == .pipelineBlocked ? .blocked : .completed
        )
    }

    private func requiredReceipt(_ manifestSHA256: String) async throws -> ResearchEvidenceReceipt {
        guard let receipt = try await receiptStore.load(manifestSHA256: manifestSHA256),
              let first = receipt.sourceSnapshots.first,
              receipt.sourceSnapshots.allSatisfy({ $0.localDay == first.localDay }) else {
            throw InternalCloudJobError.missingReceipt
        }
        return receipt
    }

    private func requiredRun(packageID: UUID) async throws -> DiaryPipelineRun {
        let archive = try await diaryArchive.snapshot()
        let matches = archive.runs.filter { $0.evidenceBundleID == packageID }
        guard !matches.isEmpty else { throw InternalCloudJobError.missingRun }
        guard matches.count == 1, let run = matches.first else { throw InternalCloudJobError.ambiguousRun }
        return run
    }

    private func snapshot(
        record: JobRecoveryRecord,
        receipt: ResearchEvidenceReceipt,
        run: DiaryPipelineRun,
        stage: InternalCloudJobStage
    ) -> InternalCloudJobSnapshot {
        InternalCloudJobSnapshot(
            manifestSHA256: record.context.manifestSHA256,
            day: receipt.sourceSnapshots[0].localDay,
            runID: run.id,
            jobID: record.latestJob?.jobID ?? record.latestAttempt?.jobID,
            stage: stage
        )
    }
}
