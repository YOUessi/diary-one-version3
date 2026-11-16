import Foundation
import Testing
@testable import DiaryOneInternal

/// APP097 storage-only fixtures: no payload, credentials, network or model execution.
struct JobRecoveryPersistenceTests {
    @Test func claimReopensWithCompleteBindingAndMetadataOnly() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization()
        let context = makeContext(authorization: authorization, priorAttemptID: UUID())
        let store = FileJobRecoveryStore(baseURL: base)
        #expect(try await store.load(manifestSHA256: context.manifestSHA256) == nil)

        let claimed = try await store.claim(authorization: authorization, context: context)
        let reopened = try await FileJobRecoveryStore(baseURL: base).load(manifestSHA256: context.manifestSHA256)
        #expect(reopened == claimed)
        #expect(reopened?.authorization == authorization)
        #expect(reopened?.context == context)
        #expect(reopened?.localRevision == 1)
        #expect(reopened?.latestAttempt == nil)
        #expect(reopened?.latestJob == nil)
        #expect(reopened?.savedResultID == nil)

        let object = try jsonObject(Data(contentsOf: journalURL(base: base, hash: context.manifestSHA256)))
        #expect(Set(object.keys) == Set([
            "schemaVersion", "authorization", "context", "localRevision",
            "cancelRequestedLocally", "preventedStart", "reconciliationRequired"
        ]))
        let savedAuthorization = try #require(object["authorization"] as? [String: Any])
        #expect(Set(savedAuthorization.keys) == Set([
            "authorizedOrigin", "contractID", "principalID", "serviceScopeID",
            "algorithmSourceSHA256", "processingProfileID", "resultSchemaSHA256"
        ]))
        let savedContext = try #require(object["context"] as? [String: Any])
        #expect(Set(savedContext.keys) == Set([
            "contract_id", "principal_id", "service_scope_id", "client_attempt_id",
            "algorithm_source_sha256", "processing_profile_id", "manifest_sha256", "parts", "prior_attempt_id"
        ]))
        let parts = try #require(savedContext["parts"] as? [[String: Any]])
        #expect(parts.count == 1)
        #expect(Set(try #require(parts.first).keys) == Set(["relative_path", "sha256", "byte_count"]))
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: journalRoot(base).path))
            == Set([".write-lock", "job-" + context.manifestSHA256 + ".json"]))
        #expect(try journalRoot(base).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func freshAttemptIDCannotReclaimTheSameManifest() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization()
        let originalContext = makeContext(authorization: authorization)
        let newContext = makeContext(authorization: authorization)
        #expect(originalContext.clientAttemptID != newContext.clientAttemptID)
        let store = FileJobRecoveryStore(baseURL: base)
        let original = try await store.claim(authorization: authorization, context: originalContext)
        let path = journalURL(base: base, hash: originalContext.manifestSHA256)
        let bytes = try Data(contentsOf: path)

        await #expect(throws: ResearchTransportError.alreadySubmitted) {
            _ = try await store.claim(authorization: authorization, context: newContext)
        }
        #expect(try Data(contentsOf: path) == bytes)
        #expect(try await FileJobRecoveryStore(baseURL: base).load(manifestSHA256: originalContext.manifestSHA256) == original)
    }

    @Test func twoIndependentStoresCannotBothClaimOneManifest() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization()
        let first = FileJobRecoveryStore(baseURL: base), second = FileJobRecoveryStore(baseURL: base)
        let firstContext = makeContext(authorization: authorization), secondContext = makeContext(authorization: authorization)
        let outcomes = await withTaskGroup(of: ClaimOutcome.self, returning: [ClaimOutcome].self) { group in
            for (store, context) in [(first, firstContext), (second, secondContext)] {
                group.addTask {
                    do {
                        let claimed = try await store.claim(authorization: authorization, context: context)
                        return .claimed(claimed.context.clientAttemptID)
                    } catch ResearchTransportError.alreadySubmitted {
                        return .alreadyClaimed
                    } catch {
                        return .unexpectedFailure
                    }
                }
            }
            var values: [ClaimOutcome] = []
            for await value in group { values.append(value) }
            return values
        }
        let winners = outcomes.compactMap { outcome -> UUID? in
            if case .claimed(let id) = outcome { return id }
            return nil
        }
        #expect(winners.count == 1)
        #expect(outcomes.filter { $0 == .alreadyClaimed }.count == 1)
        #expect(!outcomes.contains(.unexpectedFailure))
        let winner = try #require(winners.first)
        let reopened = try #require(try await FileJobRecoveryStore(baseURL: base).load(manifestSHA256: firstContext.manifestSHA256))
        #expect(reopened.context.clientAttemptID == winner)
        #expect(reopened.context == firstContext || reopened.context == secondContext)
        #expect(try await first.load(manifestSHA256: firstContext.manifestSHA256) == reopened)
        #expect(try await second.load(manifestSHA256: firstContext.manifestSHA256) == reopened)
    }

    @Test func writerFailureBeforeWritingLeavesNoClaim() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization(), context = makeContext(authorization: authorization)
        let failing = FileJobRecoveryStore(baseURL: base, writer: { _, _ in throw InjectedWriteFailure.refused })
        await #expect(throws: InjectedWriteFailure.refused) {
            _ = try await failing.claim(authorization: authorization, context: context)
        }
        #expect(!FileManager.default.fileExists(atPath: journalURL(base: base, hash: context.manifestSHA256).path))
        let reopened = FileJobRecoveryStore(baseURL: base)
        #expect(try await reopened.load(manifestSHA256: context.manifestSHA256) == nil)
        let claimed = try await reopened.claim(authorization: authorization, context: context)
        #expect(claimed.context == context)
    }

    @Test func partialWriteFailureLeavesABlockingRecord() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization(), context = makeContext(authorization: authorization)
        let partial = Data("{\"schemaVersion\":1,".utf8)
        let failing = FileJobRecoveryStore(baseURL: base, writer: { _, url in
            try partial.write(to: url, options: .atomic)
            throw InjectedWriteFailure.refused
        })
        await #expect(throws: InjectedWriteFailure.refused) {
            _ = try await failing.claim(authorization: authorization, context: context)
        }
        let reopened = FileJobRecoveryStore(baseURL: base)
        await #expect(throws: (any Error).self) { _ = try await reopened.load(manifestSHA256: context.manifestSHA256) }
        await #expect(throws: (any Error).self) {
            _ = try await reopened.claim(authorization: authorization, context: makeContext(authorization: authorization))
        }
        #expect(try Data(contentsOf: journalURL(base: base, hash: context.manifestSHA256)) == partial)
    }

    @Test func failedUpdatePreservesPreviouslySavedRecordAndBytes() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization(), context = makeContext(authorization: authorization)
        let saved = try await FileJobRecoveryStore(baseURL: base).claim(authorization: authorization, context: context)
        let path = journalURL(base: base, hash: context.manifestSHA256), bytes = try Data(contentsOf: path)
        let failing = FileJobRecoveryStore(baseURL: base, writer: { _, _ in throw InjectedWriteFailure.refused })
        await #expect(throws: InjectedWriteFailure.refused) {
            _ = try await failing.requestCancellation(manifestSHA256: context.manifestSHA256)
        }
        #expect(try Data(contentsOf: path) == bytes)
        let reopened = FileJobRecoveryStore(baseURL: base)
        #expect(try await reopened.load(manifestSHA256: context.manifestSHA256) == saved)
        #expect(try await reopened.requestCancellation(manifestSHA256: context.manifestSHA256).cancelRequestedLocally)
    }

    @Test(arguments: ["malformed", "partial", "unknown-schema", "empty", "oversized"])
    func unreadableRecordsFailClosedWithoutOverwrite(_ variant: String) async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization(), context = makeContext(authorization: authorization)
        let store = FileJobRecoveryStore(baseURL: base)
        _ = try await store.claim(authorization: authorization, context: context)
        let path = journalURL(base: base, hash: context.manifestSHA256)
        let bytes: Data
        switch variant {
        case "malformed": bytes = Data("not JSON".utf8)
        case "partial": bytes = Data("{\"schemaVersion\":1}".utf8)
        case "unknown-schema":
            var object = try jsonObject(Data(contentsOf: path))
            object["schemaVersion"] = 2
            bytes = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        case "empty": bytes = Data()
        default: bytes = Data(repeating: 0x20, count: FileJobRecoveryStore.maximumRecordBytes + 1)
        }
        try bytes.write(to: path, options: .atomic)
        let reopened = FileJobRecoveryStore(baseURL: base)
        await #expect(throws: (any Error).self) { _ = try await reopened.load(manifestSHA256: context.manifestSHA256) }
        await #expect(throws: (any Error).self) {
            _ = try await reopened.claim(authorization: authorization, context: makeContext(authorization: authorization))
        }
        await #expect(throws: (any Error).self) { _ = try await reopened.requestCancellation(manifestSHA256: context.manifestSHA256) }
        #expect(try Data(contentsOf: path) == bytes)
    }

    @Test func validRecordUnderAnotherManifestKeyCannotBeLoadedOrReclaimed() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization(), original = makeContext(authorization: authorization)
        let replacement = makeContext(authorization: authorization, hash: String(repeating: "d", count: 64))
        let store = FileJobRecoveryStore(baseURL: base)
        _ = try await store.claim(authorization: authorization, context: original)
        let path = journalURL(base: base, hash: original.manifestSHA256)
        let bytes = try JSONEncoder().encode(JobRecoveryRecord(authorization: authorization, context: replacement))
        try bytes.write(to: path, options: .atomic)
        await #expect(throws: ResearchAdmissionError.conflict) { _ = try await store.load(manifestSHA256: original.manifestSHA256) }
        await #expect(throws: ResearchAdmissionError.conflict) {
            _ = try await store.claim(authorization: authorization, context: original)
        }
        await #expect(throws: ResearchAdmissionError.conflict) { _ = try await store.requestCancellation(manifestSHA256: original.manifestSHA256) }
        #expect(try Data(contentsOf: path) == bytes)
    }

    @Test(arguments: ["record", "lock"])
    func journalAndLockSymlinksAreNeitherFollowedNorOverwritten(_ variant: String) async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization(), context = makeContext(authorization: authorization)
        let root = journalRoot(base)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let target = base.appendingPathComponent("sentinel.json")
        let bytes = try JSONEncoder().encode(JobRecoveryRecord(authorization: authorization, context: context))
        try bytes.write(to: target, options: .atomic)
        let link = variant == "record" ? journalURL(base: base, hash: context.manifestSHA256) : root.appendingPathComponent(".write-lock")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let store = FileJobRecoveryStore(baseURL: base)
        await #expect(throws: (any Error).self) { _ = try await store.load(manifestSHA256: context.manifestSHA256) }
        await #expect(throws: (any Error).self) { _ = try await store.claim(authorization: authorization, context: context) }
        #expect(try Data(contentsOf: target) == bytes)
        #expect(try link.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true)
    }

    @Test func cancellationIntentAndProofPersistAcrossIndependentStores() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization(), context = makeContext(authorization: authorization)
        let store = FileJobRecoveryStore(baseURL: base)
        _ = try await store.claim(authorization: authorization, context: context)
        let requested = try await store.requestCancellation(manifestSHA256: context.manifestSHA256)
        #expect(requested.cancelRequestedLocally)
        #expect(!requested.preventedStart)
        let reopened = FileJobRecoveryStore(baseURL: base)
        #expect(try await reopened.load(manifestSHA256: context.manifestSHA256) == requested)

        let proof = JobServiceAttempt(contractID: context.contractID, principalID: context.principalID,
            serviceScopeID: context.serviceScopeID, clientAttemptID: context.clientAttemptID,
            revision: 1, admissionState: "CANCELLED", jobID: nil, cancelRequested: true,
            cancelEffect: "PREVENTED_START", errorCode: nil)
        let cancelled = try await reopened.accept(proof, manifestSHA256: context.manifestSHA256)
        #expect(cancelled.cancelRequestedLocally)
        #expect(cancelled.preventedStart)
        #expect(cancelled.latestAttempt == proof)
        #expect(cancelled.context == context)
        #expect(try await FileJobRecoveryStore(baseURL: base).load(manifestSHA256: context.manifestSHA256) == cancelled)
        await #expect(throws: ResearchTransportError.alreadySubmitted) {
            _ = try await reopened.claim(authorization: authorization, context: makeContext(authorization: authorization))
        }
    }

    @Test func acceptedJobAndLocalResultReferenceSurviveReopen() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization(), context = makeContext(authorization: authorization), jobID = UUID()
        let store = FileJobRecoveryStore(baseURL: base)
        _ = try await store.claim(authorization: authorization, context: context)
        let attempt = JobServiceAttempt(contractID: context.contractID, principalID: context.principalID,
            serviceScopeID: context.serviceScopeID, clientAttemptID: context.clientAttemptID,
            revision: 1, admissionState: "ACCEPTED", jobID: jobID, cancelRequested: false,
            cancelEffect: "NONE", errorCode: nil)
        _ = try await store.accept(attempt, manifestSHA256: context.manifestSHA256)
        let result = JobServiceResultDescriptor(sha256: String(repeating: "e", count: 64),
            byteCount: 128, schemaSHA256: authorization.resultSchemaSHA256)
        let job = JobServiceJob(contractID: context.contractID, principalID: context.principalID,
            serviceScopeID: context.serviceScopeID, jobID: jobID, clientAttemptID: context.clientAttemptID,
            revision: 2, state: "COMPLETED", inputManifestSHA256: context.manifestSHA256,
            algorithmSourceSHA256: context.algorithmSourceSHA256, processingProfileID: context.processingProfileID,
            externalEffectState: "POSSIBLY_INCURRED", cancelRequested: false, cancelEffect: "NONE", result: result, errorCode: nil)
        let completed = try await store.accept(job, manifestSHA256: context.manifestSHA256)
        #expect(completed.canReceiveResult)
        #expect(try await FileJobRecoveryStore(baseURL: base).load(manifestSHA256: context.manifestSHA256) == completed)
        // This tests only persistence of an opaque reference, not actual result admission or saving.
        let resultID = String(repeating: "f", count: 64)
        let saved = try await store.finalizeResult(id: resultID, expected: completed)
        let reopened = FileJobRecoveryStore(baseURL: base)
        #expect(try await reopened.load(manifestSHA256: context.manifestSHA256) == saved)
        #expect(saved.latestAttempt == attempt)
        #expect(saved.latestJob == job)
        #expect(saved.savedResultID == resultID)
        #expect(try await reopened.finalizeResult(id: resultID, expected: saved) == saved)
    }

    @Test(arguments: ["cancel-empty", "quarantine-empty", "cancel-saved", "quarantine-saved"])
    func staleFinalizationCannotAddOrReplaceAResultPointer(_ variant: String) async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization(), context = makeContext(authorization: authorization)
        let store = FileJobRecoveryStore(baseURL: base)
        _ = try await store.claim(authorization: authorization, context: context)
        let completed = try await store.accept(makeCompletedJob(context: context, authorization: authorization),
            manifestSHA256: context.manifestSHA256)
        let existingResultID = variant.hasSuffix("saved") ? String(repeating: "e", count: 64) : nil
        let expected: JobRecoveryRecord
        if let existingResultID {
            expected = try await store.finalizeResult(id: existingResultID, expected: completed)
        } else {
            expected = completed
        }

        // A second instance changes the journal while the first holds a now-stale save snapshot.
        let second = FileJobRecoveryStore(baseURL: base)
        let updated: JobRecoveryRecord
        if variant.hasPrefix("cancel") {
            updated = try await second.requestCancellation(manifestSHA256: context.manifestSHA256)
            #expect(updated.cancelRequestedLocally)
        } else {
            // A conflicting Job identity must quarantine without replacing the original completed Job.
            updated = try await second.accept(makeCompletedJob(context: context, authorization: authorization),
                manifestSHA256: context.manifestSHA256)
            #expect(updated.reconciliationRequired)
            #expect(!updated.canReceiveResult)
        }
        #expect(updated != expected)
        #expect(updated.localRevision > expected.localRevision)
        let path = journalURL(base: base, hash: context.manifestSHA256), before = try Data(contentsOf: path)
        await #expect(throws: ResearchAdmissionError.conflict) {
            _ = try await store.finalizeResult(id: String(repeating: "f", count: 64), expected: expected)
        }
        #expect(try Data(contentsOf: path) == before)
        let reopened = try #require(try await FileJobRecoveryStore(baseURL: base).load(manifestSHA256: context.manifestSHA256))
        #expect(reopened == updated)
        #expect(reopened.savedResultID == existingResultID)
        #expect(reopened.latestJob == completed.latestJob)
    }

    @Test func matchingButUnreadySnapshotCannotFinalizeAResultPointer() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let authorization = try makeAuthorization(), context = makeContext(authorization: authorization)
        let store = FileJobRecoveryStore(baseURL: base)
        let expected = try await store.claim(authorization: authorization, context: context)
        #expect(!expected.canReceiveResult)
        let path = journalURL(base: base, hash: context.manifestSHA256), before = try Data(contentsOf: path)
        await #expect(throws: ResearchAdmissionError.conflict) {
            _ = try await store.finalizeResult(id: String(repeating: "f", count: 64), expected: expected)
        }
        #expect(try Data(contentsOf: path) == before)
        #expect(try await FileJobRecoveryStore(baseURL: base).load(manifestSHA256: context.manifestSHA256) == expected)
    }

    private enum InjectedWriteFailure: Error, Equatable { case refused }
    private enum ClaimOutcome: Equatable, Sendable { case claimed(UUID), alreadyClaimed, unexpectedFailure }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("JobRecoveryPersistenceTests-" + UUID().uuidString, isDirectory: true)
    }

    private func journalRoot(_ base: URL) -> URL {
        base.appendingPathComponent("CloudJobAttemptsV1", isDirectory: true)
    }

    private func journalURL(base: URL, hash: String) -> URL {
        journalRoot(base).appendingPathComponent("job-" + hash + ".json")
    }

    private func jsonObject(_ data: Data) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func makeAuthorization() throws -> JobServiceAuthorization {
        try JobServiceAuthorization(authorizedOrigin: #require(URL(string: "https://jobs.example.invalid:8443")),
            contractID: "diary_one_jobs_draft_v0.1", principalID: "fixture-principal-001",
            serviceScopeID: "fixture-scope-001", algorithmSourceSHA256: String(repeating: "b", count: 64),
            processingProfileID: "fixture_r1_no_model_v1", resultSchemaSHA256: String(repeating: "c", count: 64))
    }

    private func makeContext(authorization: JobServiceAuthorization, hash: String = String(repeating: "a", count: 64),
                         priorAttemptID: UUID? = nil) -> JobServiceContext {
        JobServiceContext(contractID: authorization.contractID, principalID: authorization.principalID,
            serviceScopeID: authorization.serviceScopeID, clientAttemptID: UUID(),
            algorithmSourceSHA256: authorization.algorithmSourceSHA256, processingProfileID: authorization.processingProfileID,
            manifestSHA256: hash, parts: [.init(relativePath: "bundle.json", sha256: hash, byteCount: 64)], priorAttemptID: priorAttemptID)
    }

    private func makeCompletedJob(context: JobServiceContext, authorization: JobServiceAuthorization) -> JobServiceJob {
        JobServiceJob(contractID: context.contractID, principalID: context.principalID,
            serviceScopeID: context.serviceScopeID, jobID: UUID(), clientAttemptID: context.clientAttemptID,
            revision: 2, state: "COMPLETED", inputManifestSHA256: context.manifestSHA256,
            algorithmSourceSHA256: context.algorithmSourceSHA256, processingProfileID: context.processingProfileID,
            externalEffectState: "POSSIBLY_INCURRED", cancelRequested: false, cancelEffect: "NONE",
            result: .init(sha256: String(repeating: "d", count: 64), byteCount: 128,
                schemaSHA256: authorization.resultSchemaSHA256), errorCode: nil)
    }
}
