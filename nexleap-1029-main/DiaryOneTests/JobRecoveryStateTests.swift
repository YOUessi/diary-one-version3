import Foundation
import Testing
@testable import DiaryOneInternal

struct JobRecoveryStateTests {
    private let jobID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    private let otherJobID = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
    private let savedID = String(repeating: "f", count: 64)

    @Test func freshClaimHasNoInventedAdmissionCancellationOrResult() throws {
        let record = try makeRecord()
        try record.validate()
        #expect(record.schemaVersion == 1)
        #expect(record.localRevision == 1)
        #expect(record.latestAttempt == nil)
        #expect(record.latestJob == nil)
        #expect(!record.cancelRequestedLocally)
        #expect(!record.preventedStart)
        #expect(!record.reconciliationRequired)
        #expect(record.savedResultID == nil)
        #expect(!record.canReceiveResult)
        #expect(try reopen(record) == record)
    }

    @Test func sameResourceOldAndIdenticalRepliesAreIdempotent() throws {
        var record = try makeRecord()
        let accepted = attempt(record, revision: 8, state: "ACCEPTED")
        try record.merge(attempt: accepted)
        let running = job(record, revision: 3, state: "RUNNING")
        try record.merge(job: running)
        let original = record
        try record.merge(attempt: accepted)
        try record.merge(attempt: attempt(record, revision: 7, state: "RECEIVING"))
        try record.merge(job: running)
        try record.merge(job: job(record, revision: 2, state: "QUEUED"))
        #expect(record == original)
    }

    @Test func attemptAndJobRevisionsAreNeverComparedAcrossResources() throws {
        var record = try makeRecord()
        try record.merge(attempt: attempt(record, revision: 900, state: "ACCEPTED"))
        try record.merge(job: job(record, revision: 1, state: "RUNNING"))
        try record.merge(job: job(record, revision: 2, state: "COMPLETED"))
        #expect(record.latestAttempt?.revision == 900)
        #expect(record.latestJob?.revision == 2)
        #expect(record.canReceiveResult)
        try record.validate()
    }

    @Test func contradictoryEqualAttemptRevisionIsQuarantinedWithoutReplacingTheSnapshot() throws {
        var record = try makeRecord()
        let accepted = attempt(record, revision: 3, state: "ACCEPTED")
        try record.merge(attempt: accepted)
        let revision = record.localRevision
        try record.merge(attempt: attempt(record, revision: 3, state: "ACCEPTED",
                                          cancelEffect: "NOT_CONFIRMED"))
        #expect(record.latestAttempt == accepted)
        #expect(record.reconciliationRequired)
        #expect(record.localRevision == revision + 1)
        #expect(!record.canReceiveResult)
        let quarantined = record
        try record.merge(attempt: attempt(record, revision: 3, state: "ACCEPTED",
                                          cancelEffect: "NOT_CONFIRMED"))
        #expect(record == quarantined)
    }

    @Test func contradictoryEqualJobRevisionIsQuarantinedAndNeverAutomaticallyCleared() throws {
        var record = try makeRecord()
        let queued = job(record, revision: 4, state: "QUEUED")
        try record.merge(job: queued)
        try record.merge(job: job(record, revision: 4, state: "RUNNING"))
        #expect(record.latestJob == queued)
        #expect(record.reconciliationRequired)
        try record.merge(job: job(record, revision: 5, state: "COMPLETED"))
        #expect(record.reconciliationRequired)
        #expect(!record.canReceiveResult)
    }

    @Test func T37PreventedStartSurvivesReopenAndLateQueuedWithLargerJobRevision() throws {
        var record = try makeRecord()
        let queued = job(record, revision: 800, state: "QUEUED")
        try record.merge(job: queued)
        try record.requestCancellation()
        try record.merge(attempt: attempt(record, revision: 1, state: "CANCELLED", boundID: jobID))
        record = try reopen(record)
        let proven = record
        try record.merge(job: job(record, revision: 801, state: "QUEUED"))
        #expect(record == proven)
        #expect(record.latestJob == queued)
        #expect(record.preventedStart)
        #expect(record.cancelRequestedLocally)
        #expect(!record.reconciliationRequired)
        #expect(!record.canReceiveResult)
    }

    @Test(arguments: ["RUNNING", "COMPLETED", "FAILED"])
    func T37ExecutionAfterPreventedStartIsQuarantined(state: String) throws {
        var record = try makeRecord()
        let queued = job(record, revision: 5, state: "QUEUED")
        try record.merge(job: queued)
        try record.merge(attempt: attempt(record, revision: 1, state: "CANCELLED", boundID: jobID))
        try record.merge(job: job(record, revision: 6, state: state))
        #expect(record.latestJob == queued)
        #expect(record.preventedStart)
        #expect(record.reconciliationRequired)
        #expect(!record.canReceiveResult)
        try record.validate()
    }

    @Test func differentJobBindingIsAConflictEvenWhenTheReplyRevisionIsLower() throws {
        var record = try makeRecord()
        let accepted = attempt(record, revision: 30, state: "ACCEPTED")
        try record.merge(attempt: accepted)
        try record.merge(job: job(record, revision: 20, state: "QUEUED"))
        let originalJob = record.latestJob
        try record.merge(attempt: attempt(record, revision: 1, state: "ACCEPTED", boundID: otherJobID))
        #expect(record.reconciliationRequired)
        #expect(record.latestAttempt == accepted)
        try record.merge(job: job(record, revision: 1, state: "QUEUED", boundID: otherJobID))
        #expect(record.latestJob == originalJob)
        #expect(!record.canReceiveResult)
    }

    @Test func T38LostCancellationResponseKeepsIntentUntilProofIsQueried() throws {
        var record = try makeRecord()
        try record.requestCancellation()
        let intentRevision = record.localRevision
        try record.requestCancellation()
        #expect(record.localRevision == intentRevision)
        record = try reopen(record)
        try record.merge(attempt: attempt(record, revision: 1, state: "RECEIVING"))
        #expect(record.cancelRequestedLocally)
        #expect(!record.preventedStart)
        #expect(!record.canReceiveResult)
        try record.merge(attempt: attempt(record, revision: 2, state: "CANCELLED"))
        record = try reopen(record)
        #expect(record.cancelRequestedLocally)
        #expect(record.preventedStart)
        #expect(!record.reconciliationRequired)
    }

    @Test func T39NotConfirmedCancellationDoesNotSwallowLegitimateCompletion() throws {
        var record = try makeRecord()
        try record.merge(job: job(record, revision: 1, state: "RUNNING"))
        try record.requestCancellation()
        try record.merge(attempt: attempt(record, revision: 20, state: "ACCEPTED",
                                          cancelEffect: "NOT_CONFIRMED"))
        record = try reopen(record)
        // The other resource's older cancel_requested=false cannot clear local intent.
        try record.merge(job: job(record, revision: 2, state: "COMPLETED"))
        #expect(record.cancelRequestedLocally)
        #expect(!record.preventedStart)
        #expect(record.canReceiveResult)
        try record.markResultSaved(id: savedID)
        try record.merge(job: job(record, revision: 3, state: "COMPLETED", cancelEffect: "ALREADY_FINISHED"))
        #expect(record.savedResultID == savedID)
        #expect(record.canReceiveResult)
        #expect(record.latestJob?.externalEffectState == "POSSIBLY_INCURRED")
    }

    @Test func T40ReopenAfterNetworkCancellationDoesNotInventBusinessCancellation() throws {
        var record = try makeRecord()
        try record.merge(job: job(record, revision: 1, state: "RUNNING"))
        record = try reopen(record)
        #expect(!record.cancelRequestedLocally)
        #expect(!record.preventedStart)
        try record.merge(job: job(record, revision: 2, state: "COMPLETED"))
        #expect(record.canReceiveResult)
        #expect(!record.cancelRequestedLocally)
        #expect(!record.preventedStart)
    }

    @Test(arguments: ["REJECTED", "CANCELLED"])
    func closedAttemptCannotRegressToReceiving(state: String) throws {
        var record = try makeRecord()
        let closed = attempt(record, revision: 1, state: state)
        try record.merge(attempt: closed)
        try record.merge(attempt: attempt(record, revision: 2, state: "RECEIVING"))
        #expect(record.latestAttempt == closed)
        #expect(record.reconciliationRequired)
        #expect(!record.canReceiveResult)
    }

    @Test(arguments: ["COMPLETED", "FAILED", "CANCELLED"])
    func terminalJobCannotRegressToRunning(state: String) throws {
        var record = try makeRecord()
        let terminal = job(record, revision: 2, state: state)
        try record.merge(job: terminal)
        try record.merge(job: job(record, revision: 3, state: "RUNNING"))
        #expect(record.latestJob == terminal)
        #expect(record.reconciliationRequired)
        #expect(!record.canReceiveResult)
    }

    @Test func reliableJobBindingCannotBeRemovedOrChangedByAttemptUpdates() throws {
        var record = try makeRecord()
        let accepted = attempt(record, revision: 1, state: "ACCEPTED")
        try record.merge(attempt: accepted)
        try record.merge(attempt: attempt(record, revision: 2, state: "RECONCILIATION_REQUIRED"))
        #expect(record.latestAttempt == accepted)
        #expect(record.reconciliationRequired)
        var another = try makeRecord()
        try another.merge(attempt: attempt(another, revision: 1, state: "ACCEPTED"))
        try another.merge(job: job(another, revision: 1, state: "QUEUED", boundID: otherJobID))
        #expect(another.latestJob == nil)
        #expect(another.reconciliationRequired)
    }

    @Test func rejectedAttemptCannotLaterAcquireAJob() throws {
        var record = try makeRecord()
        try record.merge(attempt: attempt(record, revision: 1, state: "REJECTED"))
        try record.merge(job: job(record, revision: 1, state: "QUEUED"))
        #expect(record.latestAttempt?.admissionState == "REJECTED")
        #expect(record.latestJob == nil)
        #expect(record.reconciliationRequired)
    }

    @Test func proofConflictingWithEarlierExecutionIsRetainedButCannotDeliverResult() throws {
        var record = try makeRecord()
        let running = job(record, revision: 1, state: "RUNNING")
        try record.merge(job: running)
        try record.merge(attempt: attempt(record, revision: 1, state: "CANCELLED", boundID: jobID))
        #expect(record.latestJob == running)
        #expect(record.latestAttempt == nil)
        #expect(record.preventedStart)
        #expect(record.reconciliationRequired)
        #expect(!record.canReceiveResult)
        try reopen(record).validate()
    }

    @Test func malformedOrForeignWireRepliesThrowWithoutMutatingAnyFact() throws {
        var record = try makeRecord()
        try record.merge(job: job(record, revision: 4, state: "RUNNING"))
        let original = record
        #expect(throws: JobServiceError.identityMismatch) {
            try record.merge(attempt: attempt(record, revision: 1, state: "ACCEPTED", principal: "another-owner"))
        }
        #expect(record == original)
        #expect(throws: JobServiceError.invalidWire) {
            try record.merge(job: job(record, revision: 0, state: "QUEUED"))
        }
        #expect(record == original)
        #expect(throws: JobServiceError.identityMismatch) {
            try record.merge(job: job(record, revision: 5, state: "COMPLETED", principal: "another-owner"))
        }
        #expect(record == original)
    }

    @Test func savedResultReferenceSurvivesContradictoryFailureAndCannotBeReplaced() throws {
        var record = try makeRecord()
        let completed = job(record, revision: 1, state: "COMPLETED")
        try record.merge(job: completed)
        try record.markResultSaved(id: savedID)
        let saved = record
        try record.markResultSaved(id: savedID)
        #expect(record == saved)
        #expect(throws: JobRecoveryStateError.invalidResultReference) {
            try record.markResultSaved(id: String(repeating: "b", count: 64))
        }
        #expect(record == saved)
        try record.merge(job: job(record, revision: 2, state: "FAILED"))
        #expect(record.latestJob == completed)
        #expect(record.savedResultID == savedID)
        #expect(record.reconciliationRequired)
        #expect(!record.canReceiveResult)
        try record.markResultSaved(id: savedID)
        #expect(record.savedResultID == savedID)
    }

    @Test func resultCannotBeSavedBeforeCompletionOrAsUserText() throws {
        var record = try makeRecord()
        let original = record
        #expect(throws: JobRecoveryStateError.resultUnavailable) { try record.markResultSaved(id: savedID) }
        #expect(throws: JobRecoveryStateError.invalidResultReference) {
            try record.markResultSaved(id: "A user's private story")
        }
        #expect(record == original)
    }

    @Test func serverReconciliationMayResolveToCompletionWithoutClearingLocalQuarantine() throws {
        var record = try makeRecord()
        try record.merge(job: job(record, revision: 1, state: "RECONCILIATION_REQUIRED"))
        #expect(!record.canReceiveResult)
        #expect(!record.reconciliationRequired)
        try record.merge(job: job(record, revision: 2, state: "COMPLETED"))
        #expect(record.canReceiveResult)
        // The local flag represents contradictory client evidence, not the server's temporary state.
        try record.merge(job: job(record, revision: 2, state: "FAILED"))
        #expect(record.reconciliationRequired)
        #expect(!record.canReceiveResult)
    }

    @Test func externalEffectsAndConfirmedServerCancellationCannotRegress() throws {
        var record = try makeRecord()
        let reported = job(record, revision: 1, state: "RUNNING", externalEffect: "REPORTED",
                           cancelEffect: "NOT_CONFIRMED")
        try record.merge(job: reported)
        try record.merge(job: job(record, revision: 2, state: "RUNNING"))
        #expect(record.latestJob == reported)
        #expect(record.reconciliationRequired)
    }

    @Test func changingASealedResultDescriptorIsQuarantined() throws {
        var record = try makeRecord()
        let completed = job(record, revision: 1, state: "COMPLETED")
        try record.merge(job: completed)
        try record.merge(job: job(record, revision: 2, state: "COMPLETED", resultHash: String(repeating: "a", count: 64)))
        #expect(record.latestJob == completed)
        #expect(record.reconciliationRequired)
        #expect(!record.canReceiveResult)
    }

    @Test func decodedUnsupportedOrInconsistentRecordsFailValidation() throws {
        let record = try makeRecord()
        for (key, value) in [("schemaVersion", 2), ("localRevision", 0)] {
            let mutated = try replacing(record, key: key, value: value)
            #expect(throws: JobRecoveryStateError.invalidRecord) { try mutated.validate() }
        }
        var cancelled = record
        try cancelled.merge(attempt: attempt(cancelled, revision: 1, state: "CANCELLED"))
        let removedProof = try replacing(cancelled, key: "preventedStart", value: false)
        #expect(throws: JobRecoveryStateError.invalidRecord) { try removedProof.validate() }
    }

    @Test func localRevisionOverflowCannotPartiallyApplyCancellation() throws {
        var record = try replacing(makeRecord(), key: "localRevision", value: Int.max)
        let original = record
        #expect(throws: JobRecoveryStateError.revisionExhausted) { try record.requestCancellation() }
        #expect(record == original)
    }

    private func makeRecord() throws -> JobRecoveryRecord {
        let authorization = try JobServiceAuthorization(authorizedOrigin: URL(string: "https://jobs.example.invalid")!,
            contractID: "diary_one_jobs_draft_v0.1", principalID: "fixture-owner", serviceScopeID: "fixture-scope",
            algorithmSourceSHA256: String(repeating: "a", count: 64), processingProfileID: "fixture_r1_no_model_v1",
            resultSchemaSHA256: String(repeating: "b", count: 64))
        let manifest = String(repeating: "c", count: 64)
        let context = JobServiceContext(contractID: authorization.contractID, principalID: authorization.principalID,
            serviceScopeID: authorization.serviceScopeID,
            clientAttemptID: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
            algorithmSourceSHA256: authorization.algorithmSourceSHA256, processingProfileID: authorization.processingProfileID,
            manifestSHA256: manifest, parts: [.init(relativePath: "bundle.json", sha256: manifest, byteCount: 16)])
        return JobRecoveryRecord(authorization: authorization, context: context)
    }

    private func attempt(_ record: JobRecoveryRecord, revision: Int, state: String, boundID: UUID? = nil,
                         cancelEffect: String? = nil, principal: String? = nil) -> JobServiceAttempt {
        let effect = cancelEffect ?? (state == "CANCELLED" ? "PREVENTED_START" : "NONE")
        return JobServiceAttempt(contractID: record.context.contractID, principalID: principal ?? record.context.principalID,
            serviceScopeID: record.context.serviceScopeID, clientAttemptID: record.context.clientAttemptID,
            revision: revision, admissionState: state, jobID: boundID ?? (state == "ACCEPTED" ? jobID : nil),
            cancelRequested: effect != "NONE", cancelEffect: effect, errorCode: state == "REJECTED" ? "EVIDENCE_INVALID" : nil)
    }

    private func job(_ record: JobRecoveryRecord, revision: Int, state: String, boundID: UUID? = nil,
                     externalEffect: String? = nil, cancelEffect: String? = nil, principal: String? = nil,
                     resultHash: String? = nil) -> JobServiceJob {
        let effect = cancelEffect ?? (state == "CANCELLED" ? "PREVENTED_START" : "NONE")
        let external = externalEffect ?? (["QUEUED", "CANCELLED"].contains(state) ? "NOT_STARTED" : "POSSIBLY_INCURRED")
        let result: JobServiceResultDescriptor? = state == "COMPLETED"
            ? .init(sha256: resultHash ?? String(repeating: "d", count: 64), byteCount: 128,
                    schemaSHA256: record.authorization.resultSchemaSHA256) : nil
        return JobServiceJob(contractID: record.context.contractID, principalID: principal ?? record.context.principalID,
            serviceScopeID: record.context.serviceScopeID, jobID: boundID ?? jobID,
            clientAttemptID: record.context.clientAttemptID, revision: revision, state: state,
            inputManifestSHA256: record.context.manifestSHA256, algorithmSourceSHA256: record.context.algorithmSourceSHA256,
            processingProfileID: record.context.processingProfileID, externalEffectState: external,
            cancelRequested: effect != "NONE", cancelEffect: effect, result: result,
            errorCode: state == "FAILED" ? "FIXTURE_FAILURE" : nil)
    }

    private func reopen(_ record: JobRecoveryRecord) throws -> JobRecoveryRecord {
        let bytes = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(JobRecoveryRecord.self, from: bytes)
        try decoded.validate()
        return decoded
    }

    private func replacing(_ record: JobRecoveryRecord, key: String, value: Any) throws -> JobRecoveryRecord {
        let data = try JSONEncoder().encode(record)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object[key] = value
        return try JSONDecoder().decode(JobRecoveryRecord.self, from: JSONSerialization.data(withJSONObject: object))
    }
}
