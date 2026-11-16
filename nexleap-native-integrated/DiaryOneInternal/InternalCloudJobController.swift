import Foundation
import Observation

@MainActor
@Observable
final class InternalCloudJobController {
    typealias PipelineFactory = @Sendable (InternalCloudConnectionProfile) throws -> InternalCloudJobPipeline

    private struct PendingUpload {
        let pipeline: InternalCloudJobPipeline
        let draft: InternalCloudUploadDraft
    }

    let storageNamespace: String
    var endpointText = ""
    var bearerTokenDraft = ""
    var certificatePinText = ""
    var hasSavedProfile = false
    var isSavingProfile = false
    var isCheckingService = false
    var isWorking = false
    var isUploadConfirmationPresented = false
    var processingDay: LocalDay?
    var uploadSummary: InternalCloudUploadSummary?
    var statusMessage = "Configure the Internal staging connection on this iPhone."
    var statusIsError = false
    var productRefreshRevision = 0

    @ObservationIgnored private let profileStore: InternalCloudConnectionStore
    @ObservationIgnored private let makePipeline: PipelineFactory
    @ObservationIgnored private var savedProfile: InternalCloudConnectionProfile?
    @ObservationIgnored private var pendingUpload: PendingUpload?
    @ObservationIgnored private var didStart = false

    init(
        storageNamespace: String,
        profileStore: InternalCloudConnectionStore = InternalCloudConnectionStore(),
        pipelineFactory: PipelineFactory? = nil
    ) {
        self.storageNamespace = storageNamespace
        self.profileStore = profileStore
        self.makePipeline = pipelineFactory ?? { profile in
            try InternalCloudJobPipeline.live(storageNamespace: storageNamespace, profile: profile)
        }
    }

    var blocksLibraryChanges: Bool {
        isWorking || pendingUpload != nil
    }

    var isConnectionBusy: Bool {
        isSavingProfile || isCheckingService || isWorking || pendingUpload != nil
    }

    var confirmationButtonTitle: String {
        guard let uploadSummary else { return "Upload Imported Evidence" }
        return "Upload \(uploadSummary.importedItemCount) Imported Item\(uploadSummary.importedItemCount == 1 ? "" : "s")"
    }

    var confirmationMessage: String {
        guard let summary = uploadSummary else { return "No upload is prepared." }
        let originals = ByteCountFormatter.string(fromByteCount: summary.importedBytes, countStyle: .file)
        let evidence = ByteCountFormatter.string(fromByteCount: Int64(summary.evidenceBytes), countStyle: .file)
        return "Day \(summary.day.rawValue): \(summary.photoCount) photo(s), \(summary.videoCount) video(s), \(summary.importedItemCount) total (\(originals)). This sends \(evidence) of generated R2 evidence plus its manifest—not originals, GPS, Photos identifiers, My story, or any unimported Photos item."
    }

    func start() async {
        guard !didStart else { return }
        didStart = true
        await loadProfile()
        guard savedProfile != nil else { return }
        await resumeOutstandingJobs(continuePolling: true)
    }

    func saveProfile() async {
        guard !isSavingProfile, !isCheckingService, !isWorking, pendingUpload == nil else { return }
        isSavingProfile = true
        defer { isSavingProfile = false }
        do {
            let endpointValue = endpointText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let endpoint = URL(string: endpointValue) else {
                throw InternalCloudConnectionError.invalidProfile
            }
            let bearer = bearerTokenDraft.isEmpty ? savedProfile?.bearerToken ?? "" : bearerTokenDraft
            let profile = try InternalCloudConnectionProfile(
                endpoint: endpoint,
                bearerToken: bearer,
                certificateSHA256: certificatePinText
            )
            try await profileStore.save(profile)
            savedProfile = profile
            endpointText = profile.endpoint.absoluteString
            certificatePinText = profile.certificateSHA256
            bearerTokenDraft = ""
            hasSavedProfile = true
            statusMessage = "Connection profile saved only in this iPhone’s Keychain. No request was sent."
            statusIsError = false
        } catch {
            statusMessage = "The connection profile is incomplete or invalid. Nothing was sent."
            statusIsError = true
        }
    }

    func checkService() async {
        guard !isCheckingService, !isSavingProfile, !isWorking, pendingUpload == nil else { return }
        guard let profile = savedProfile else {
            statusMessage = "Save a complete connection profile before checking the service."
            statusIsError = true
            return
        }
        isCheckingService = true
        defer { isCheckingService = false }
        do {
            let pipeline = try makePipeline(profile)
            try await pipeline.checkService()
            statusMessage = "Secure service identity and R2 limits verified. No media was sent."
            statusIsError = false
        } catch {
            statusMessage = "Secure service check failed. No media was sent. Verify the endpoint, token, and certificate pin."
            statusIsError = true
        }
    }

    /// Local preparation only. The returned in-memory capability is deliberately
    /// inaccessible to the view; only confirmUpload can invoke submitOnce.
    func prepareUpload(for day: LocalDay) async {
        guard !isWorking, !isSavingProfile, !isCheckingService, pendingUpload == nil else { return }
        guard let profile = savedProfile else {
            statusMessage = "Save and verify the Internal cloud connection before preparing an upload."
            statusIsError = true
            return
        }
        isWorking = true
        processingDay = day
        statusMessage = "Preparing generated R2 evidence locally…"
        statusIsError = false
        defer { isWorking = false }
        do {
            let pipeline = try makePipeline(profile)
            let draft = try await pipeline.prepare(day: day)
            pendingUpload = PendingUpload(pipeline: pipeline, draft: draft)
            uploadSummary = draft.summary
            isUploadConfirmationPresented = true
            statusMessage = "Evidence is ready locally. Nothing has been uploaded."
        } catch {
            pendingUpload = nil
            uploadSummary = nil
            processingDay = nil
            statusMessage = "Local evidence preparation failed. Nothing was uploaded."
            statusIsError = true
        }
    }

    func cancelPreparedUpload() {
        guard pendingUpload != nil else { return }
        pendingUpload = nil
        uploadSummary = nil
        isUploadConfirmationPresented = false
        processingDay = nil
        statusMessage = "Upload cancelled. No network request was made for this evidence."
        statusIsError = false
    }

    /// Synchronously consumes the one in-memory capability before the dialog is
    /// dismissed, so dismissal and a button task cannot race into two outcomes.
    func confirmUpload() {
        guard !isWorking, let pendingUpload else { return }
        self.pendingUpload = nil
        uploadSummary = nil
        isUploadConfirmationPresented = false
        isWorking = true
        processingDay = pendingUpload.draft.summary.day
        statusMessage = "Submitting this confirmed evidence once…"
        statusIsError = false
        Task { await performConfirmedUpload(pendingUpload) }
    }

    func uploadConfirmationDismissed() {
        if pendingUpload != nil { cancelPreparedUpload() }
    }

    private func performConfirmedUpload(_ pendingUpload: PendingUpload) async {
        defer {
            isWorking = false
            processingDay = nil
        }
        let hash = pendingUpload.draft.package.request.manifestSHA256
        do {
            let snapshot = try await pendingUpload.pipeline.submitOnce(pendingUpload.draft)
            if apply(snapshot) { return }
        } catch ResearchTransportError.outcomeUnconfirmed {
            statusMessage = "The submit response was lost or uncertain. Checking only the original attempt—no second upload."
            statusIsError = false
        } catch ResearchTransportError.alreadySubmitted {
            statusMessage = "This evidence already has an original attempt. Resuming it without another upload."
            statusIsError = false
        } catch {
            statusMessage = "The confirmed upload could not establish a new job. No automatic retry will occur."
            statusIsError = true
            return
        }
        await poll(pipeline: pendingUpload.pipeline, manifestSHA256: hash)
    }

    func resumeOutstandingJobs(continuePolling: Bool = true) async {
        guard !isWorking, !isSavingProfile, !isCheckingService, pendingUpload == nil,
              let profile = savedProfile else { return }
        isWorking = true
        statusMessage = "Checking saved cloud attempts. No new upload can occur."
        statusIsError = false
        defer {
            isWorking = false
            processingDay = nil
        }
        do {
            let pipeline = try makePipeline(profile)
            let hashes = try await pipeline.manifestSHA256sRequiringRecovery()
            guard !hashes.isEmpty else {
                statusMessage = "No unfinished cloud attempt needs recovery."
                return
            }
            var activeHash: String?
            for hash in hashes {
                let snapshot = try await pipeline.reconcile(manifestSHA256: hash)
                processingDay = snapshot.day
                if !apply(snapshot) { activeHash = hash }
            }
            if continuePolling, let activeHash {
                await poll(pipeline: pipeline, manifestSHA256: activeHash)
            }
        } catch {
            statusMessage = "A saved attempt still needs recovery. No new upload was made. Check the secure connection and use Resume."
            statusIsError = true
        }
    }

    /// Two minutes maximum. Every iteration is a GET-only reconciliation of the
    /// same durable attempt; errors stop polling and never create another job.
    private func poll(pipeline: InternalCloudJobPipeline, manifestSHA256: String) async {
        for _ in 0..<40 {
            do {
                try await Task.sleep(nanoseconds: 3_000_000_000)
                let snapshot = try await pipeline.reconcile(manifestSHA256: manifestSHA256)
                processingDay = snapshot.day
                if apply(snapshot) { return }
            } catch is CancellationError {
                statusMessage = "Polling paused. The original attempt remains saved for Resume."
                statusIsError = false
                return
            } catch {
                statusMessage = "Polling paused because the original attempt could not be checked. No new upload was made."
                statusIsError = true
                return
            }
        }
        statusMessage = "The original job is still processing. It remains saved; use Resume later without uploading again."
        statusIsError = false
    }

    /// Returns true for a terminal state.
    private func apply(_ snapshot: InternalCloudJobSnapshot) -> Bool {
        processingDay = snapshot.day
        switch snapshot.stage {
        case .queued:
            statusMessage = "The original job is queued. Waiting without resubmitting…"
            statusIsError = false
            return false
        case .processing:
            statusMessage = "The original job is processing in the cloud. No second job will be created."
            statusIsError = false
            return false
        case .needsReconciliation:
            statusMessage = "The original job needs another status check. It remains the only allowed attempt."
            statusIsError = false
            return false
        case .completed:
            statusMessage = "Cloud result admitted and published to Diary."
            statusIsError = false
            productRefreshRevision &+= 1
            return true
        case .blocked:
            statusMessage = "The pipeline completed but blocked publication of curated memory."
            statusIsError = true
            productRefreshRevision &+= 1
            return true
        case .failed:
            statusMessage = "The original cloud job ended without a publishable result."
            statusIsError = true
            return true
        }
    }

    private func loadProfile() async {
        do {
            guard let profile = try await profileStore.load() else {
                hasSavedProfile = false
                return
            }
            savedProfile = profile
            endpointText = profile.endpoint.absoluteString
            certificatePinText = profile.certificateSHA256
            bearerTokenDraft = ""
            hasSavedProfile = true
            statusMessage = "Connection profile opened from this iPhone’s Keychain."
            statusIsError = false
        } catch {
            savedProfile = nil
            hasSavedProfile = false
            statusMessage = "The saved connection profile could not be opened on this iPhone."
            statusIsError = true
        }
    }
}
