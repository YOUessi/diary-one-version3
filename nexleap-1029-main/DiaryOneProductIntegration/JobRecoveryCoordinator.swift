import Foundation

/// One offline-testable use case across preflight, local durability, submit, query and admission.
/// No App composition root uses this yet; no real configuration or default transport is installed.
struct JobRecoveryCoordinator: Sendable {
    let client: JobServiceClient
    let journal: FileJobRecoveryStore
    let legacyDispatches: FileResearchDispatchStore
    let results: FileResearchAttemptStore
    let adapter: X02V041ResearchAdapter
    let expectedProvider: String
    let expectedModel: String
    let evidenceReceipts: FileResearchEvidenceReceiptStore
    private let makeClientAttemptID: @Sendable () -> UUID

    init(client: JobServiceClient, journal: FileJobRecoveryStore,
         legacyDispatches: FileResearchDispatchStore, results: FileResearchAttemptStore,
         adapter: X02V041ResearchAdapter, expectedProvider: String, expectedModel: String,
         evidenceReceipts: FileResearchEvidenceReceiptStore? = nil,
         makeClientAttemptID: @escaping @Sendable () -> UUID = { UUID() }) {
        self.client = client; self.journal = journal; self.legacyDispatches = legacyDispatches
        self.results = results; self.adapter = adapter
        self.expectedProvider = expectedProvider; self.expectedModel = expectedModel
        self.evidenceReceipts = evidenceReceipts ?? .init(baseURL: journal.storageBaseURL)
        self.makeClientAttemptID = makeClientAttemptID
    }

    func submitOnce(package: ResearchEvidencePackage, selectedIDs: [UUID], library: FileRawAssetStore) async throws -> JobRecoveryRecord {
        try requireCompatibleAdapter(request: package.request)
        let hash = package.request.manifestSHA256
        guard try await journal.load(manifestSHA256: hash) == nil,
              try await legacyDispatches.load(manifestSHA256: hash) == nil else {
            throw ResearchTransportError.alreadySubmitted
        }
        let preflight = try await client.preflight()
        let payload = try await package.checkedPayload(selectedIDs: selectedIDs, store: library)
        let context = try JobServiceContext.make(authorization: client.authorization,
            clientAttemptID: makeClientAttemptID(), payload: payload)
        try Task.checkCancellation()
        // A receipt is local provenance, not permission to submit. A subsequent failed claim
        // can leave it orphaned, but neither guard is ever removed to turn that into a retry.
        _ = try await evidenceReceipts.save(package: package)
        // Win the cross-client guard before publishing a new attempt-ID mapping. If an old
        // client wins this race, its request must not be misrepresented as our unused UUID.
        // If the following journal save fails, keep this guard and send nothing.
        try await legacyDispatches.claim(payload.request,
            endpoint: client.authorization.authorizedOrigin.appendingPathComponent("v1/jobs"))
        _ = try await journal.claim(authorization: client.authorization, context: context)
        do {
            try Task.checkCancellation()
            let job = try await client.submit(checkedPayload: payload, context: context, preflight: preflight)
            return try await journal.accept(job, manifestSHA256: hash)
        } catch {
            // HTTP refusal, cancellation and a lost reply all retain the same durable claim.
            // This error does not assert that bytes left the device or that a model executed.
            throw ResearchTransportError.outcomeUnconfirmed
        }
    }

    /// Reopening uses the originally bound manifest and identity; it never calls POST jobs.
    func recover(request: ResearchRequestSnapshot) async throws -> JobRecoveryRecord {
        try await recover(record: boundRecord(request))
    }

    /// Status recovery must remain possible when the original package is missing or corrupt.
    /// The original journal, not the receipt, is the sole source of attempt ID and authority.
    func recoverPersisted(manifestSHA256: String) async throws -> JobRecoveryRecord {
        try await recover(record: boundRecord(manifestSHA256: manifestSHA256))
    }

    private func recover(record original: JobRecoveryRecord) async throws -> JobRecoveryRecord {
        var record = original
        let hash = record.context.manifestSHA256
        let attempt = try await client.queryAttempt(context: record.context)
        record = try await journal.accept(attempt, manifestSHA256: hash)
        // Isolation blocks receiving, not read-only reconciliation of the original Job.
        let id = record.latestJob?.jobID ?? record.latestAttempt?.jobID
        if let id {
            let job = try await client.queryJob(id: id, context: record.context)
            record = try await journal.accept(job, manifestSHA256: hash)
        }
        return record
    }

    func requestCancellation(request: ResearchRequestSnapshot) async throws -> JobRecoveryRecord {
        try await cancel(record: boundRecord(request))
    }

    func requestPersistedCancellation(manifestSHA256: String) async throws -> JobRecoveryRecord {
        try await cancel(record: boundRecord(manifestSHA256: manifestSHA256))
    }

    private func cancel(record existing: JobRecoveryRecord) async throws -> JobRecoveryRecord {
        let hash = existing.context.manifestSHA256
        _ = try await journal.requestCancellation(manifestSHA256: hash)
        // Cancellation intent is durable even if the business cancel response is lost.
        let attempt = try await client.cancel(context: existing.context)
        return try await journal.accept(attempt, manifestSHA256: hash)
    }

    /// Low-level offline compatibility path. Formal product wiring must use the persisted
    /// entry below with a current ledger, not this request-only test/admission primitive.
    func receiveResult(request: ResearchRequestSnapshot) async throws -> JobRecoveryRecord {
        try await receiveResult(request: request, validateSources: {})
    }

    func receivePersistedResult(manifestSHA256: String, library: FileRawAssetStore) async throws -> JobRecoveryRecord {
        // Do not even inspect a receipt in order to reconstruct a missing/corrupt journal.
        let original = try await boundRecord(manifestSHA256: manifestSHA256)
        let package = try await evidenceReceipts.reopen(manifestSHA256: manifestSHA256)
        return try await receiveResult(request: package.request, validateSources: {
            let payload = try await package.checkedPayload(selectedIDs: package.selectedRawAssetIDs, store: library)
            let reconstructed = try JobServiceContext.make(authorization: original.authorization,
                clientAttemptID: original.context.clientAttemptID, payload: payload)
            let current = try await boundRecord(manifestSHA256: manifestSHA256)
            guard reconstructed.parts == original.context.parts, current.context == original.context else {
                throw ResearchAdmissionError.conflict
            }
        })
    }

    private func receiveResult(request: ResearchRequestSnapshot,
                               validateSources: @Sendable () async throws -> Void) async throws -> JobRecoveryRecord {
        try requireCompatibleAdapter(request: request)
        try await validateSources()
        let record = try await boundRecord(request)
        guard record.canReceiveResult, let job = record.latestJob else {
            throw ResearchAdmissionError.invalid("job result not safely available")
        }
        let bytes = try await client.result(job: job, context: record.context)
        try await validateSources()
        let admitted = try adapter.admit(resultData: bytes, request: request)
        let trace = try JSONDecoder().decode(ResearchJSONValue.self, from: bytes).required("trace")
        guard !expectedProvider.isEmpty, !expectedModel.isEmpty,
              try trace.text("provider") == expectedProvider, try trace.text("model") == expectedModel else {
            throw ResearchAdmissionError.invalid("job result provider/model mismatch")
        }
        // Recheck after the await. A cancellation proof or conflicting newer state cannot be
        // ignored simply because an earlier GET result completed. No automatic Diary publish.
        let latest = try await boundRecord(request)
        guard latest.canReceiveResult, latest.latestJob?.jobID == job.jobID,
              latest.latestJob?.result == job.result else { throw ResearchAdmissionError.conflict }
        // The append-only research archive is staging, not a Diary item or an availability
        // pointer. A concurrent change can leave unlinked staged bytes; it cannot grant them
        // to the consumer. Publish the pointer only under a final locked revision check.
        try await results.append(admitted)
        // Recheck after asynchronous archive I/O too. Failure may leave unlinked staging,
        // never a new saved-result pointer. This is not a cross-store atomic Diary publish;
        // the future Diary publisher must independently validate current source eligibility.
        try await validateSources()
        return try await journal.finalizeResult(id: admitted.id, expected: latest)
    }

    private func boundRecord(_ request: ResearchRequestSnapshot) async throws -> JobRecoveryRecord {
        let record = try await boundRecord(manifestSHA256: request.manifestSHA256)
        guard record.context.manifestSHA256 == PinnedResearchSchema.digest(request.manifestData),
              record.context.parts.contains(where: {
                $0.relativePath == "bundle.json" && $0.sha256 == request.manifestSHA256 && $0.byteCount == request.manifestData.count
              }) else { throw ResearchAdmissionError.conflict }
        return record
    }

    private func boundRecord(manifestSHA256: String) async throws -> JobRecoveryRecord {
        guard let record = try await journal.load(manifestSHA256: manifestSHA256),
              record.authorization == client.authorization else { throw ResearchAdmissionError.conflict }
        try record.validate()
        return record
    }

    private func requireCompatibleAdapter(request: ResearchRequestSnapshot) throws {
        guard request.revision == adapter.revision, results.revision == adapter.revision,
              client.authorization.resultSchemaSHA256 == adapter.revision.outputSHA256 else {
            throw ResearchAdmissionError.invalid("job result schema requires a different algorithm adapter")
        }
        // Both revisions are pinned to sealed source, not merely the unchanged
        // V04.1 string: R2 also offers a legacy V03-compatible output schema.
        // This does not activate any live endpoint or authorize a model provider.
        guard client.authorization.algorithmSourceSHA256 == adapter.revision.sourceSHA256 else {
            throw ResearchAdmissionError.invalid("algorithm source mismatch")
        }
        try JobServiceValidation.identity(expectedProvider)
        try JobServiceValidation.identity(expectedModel)
        // Source/profile semantic compatibility still needs an explicit version handoff.
        // This structural gate cannot certify an arbitrary future algorithm revision.
    }
}
