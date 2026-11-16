import Foundation
import Testing
import UIKit
@testable import DiaryOneInternal

private final class JobRecoveryFixtureBundle: NSObject {}

/// In-process fake service only. There is no URLSession or real account in this suite.
private actor RecoveryServiceFixture {
    let authorization: JobServiceAuthorization
    let resultBytes: Data
    let losesSubmissionReply: Bool
    let losesCancelReply: Bool
    let beforeResultReply: (@Sendable () throws -> Void)?
    private(set) var requests: [URLRequest] = []
    private(set) var context: JobServiceContext?
    private let jobID = UUID()

    init(authorization: JobServiceAuthorization, resultBytes: Data,
         losesSubmissionReply: Bool = false, losesCancelReply: Bool = false,
         beforeResultReply: (@Sendable () throws -> Void)? = nil) {
        self.authorization = authorization; self.resultBytes = resultBytes
        self.losesSubmissionReply = losesSubmissionReply; self.losesCancelReply = losesCancelReply
        self.beforeResultReply = beforeResultReply
    }

    func perform(_ request: URLRequest, limit: Int) throws -> ResearchHTTPResponse {
        requests.append(request)
        let path = try #require(request.url).path
        if path == "/v1/service-info" {
            return try response([
                "contract_id": authorization.contractID, "principal_id": authorization.principalID,
                "service_scope_id": authorization.serviceScopeID, "deployment_id": "in-process-only",
                "algorithm_source_sha256": authorization.algorithmSourceSHA256,
                "accepted_profile_ids": [authorization.processingProfileID], "accepting_jobs": true,
                "limits": ["max_request_bytes": 1_000_000, "max_request_context_bytes": 65_536,
                    "max_manifest_bytes": 100_000, "max_result_bytes": 1_000_000,
                    "max_assets": 2, "max_frames": 2, "max_queued_jobs": 1]])
        }
        if path == "/v1/jobs", request.httpMethod == "POST" {
            let body = try #require(request.httpBody)
            let headerEnd = try #require(body.range(of: Data("\r\n\r\n".utf8))).upperBound
            let ending = try #require(body.range(of: Data("\r\n--".utf8), in: headerEnd..<body.endIndex)).lowerBound
            #expect(String(decoding: body[..<headerEnd], as: UTF8.self).contains("name=\"request_context\""))
            context = try JSONDecoder().decode(JobServiceContext.self, from: body[headerEnd..<ending])
            try #require(context).validate(authorization: authorization)
            if losesSubmissionReply { throw URLError(.networkConnectionLost) }
            var object = try dictionary(job(completed: false))
            object["replayed"] = false
            return try response(object, status: 202)
        }
        let bound = try #require(context)
        if path == "/v1/attempts/\(bound.clientAttemptID.uuidString.lowercased())/cancel" {
            if losesCancelReply { throw URLError(.networkConnectionLost) }
            return try encoded(attempt(cancelled: true))
        }
        if path == "/v1/attempts/\(bound.clientAttemptID.uuidString.lowercased())" {
            return try encoded(attempt())
        }
        if path == "/v1/jobs/\(jobID.uuidString.lowercased())" { return try encoded(job(completed: true)) }
        if path == "/v1/jobs/\(jobID.uuidString.lowercased())/result" {
            #expect(limit == resultBytes.count)
            try beforeResultReply?()
            return .init(status: 200, contentType: "application/json", body: resultBytes)
        }
        throw JobServiceError.invalidWire
    }

    private func attempt(cancelled: Bool = false) throws -> JobServiceAttempt {
        let c = try #require(context)
        return .init(contractID: c.contractID, principalID: c.principalID, serviceScopeID: c.serviceScopeID,
            clientAttemptID: c.clientAttemptID, revision: cancelled ? 4 : 2, admissionState: "ACCEPTED",
            jobID: jobID, cancelRequested: cancelled, cancelEffect: cancelled ? "NOT_CONFIRMED" : "NONE", errorCode: nil)
    }
    private func job(completed: Bool) throws -> JobServiceJob {
        let c = try #require(context)
        return .init(contractID: c.contractID, principalID: c.principalID, serviceScopeID: c.serviceScopeID,
            jobID: jobID, clientAttemptID: c.clientAttemptID, revision: completed ? 3 : 1,
            state: completed ? "COMPLETED" : "QUEUED", inputManifestSHA256: c.manifestSHA256,
            algorithmSourceSHA256: c.algorithmSourceSHA256, processingProfileID: c.processingProfileID,
            externalEffectState: completed ? "POSSIBLY_INCURRED" : "NOT_STARTED", cancelRequested: false,
            cancelEffect: "NONE", result: completed ? .init(sha256: PinnedResearchSchema.digest(resultBytes),
                byteCount: resultBytes.count, schemaSHA256: authorization.resultSchemaSHA256) : nil, errorCode: nil)
    }
    private func dictionary<T: Encodable>(_ value: T) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }
    private func encoded<T: Encodable>(_ value: T) throws -> ResearchHTTPResponse {
        try response(dictionary(value))
    }
    private func response(_ body: [String: Any], status: Int = 200) throws -> ResearchHTTPResponse {
        .init(status: status, contentType: "application/json", body: try JSONSerialization.data(withJSONObject: body))
    }
}

struct JobRecoveryCoordinatorTests {
    @Test(arguments: [ResearchAlgorithmRevision.r1, .r2])
    func persistedEntryReopensOriginalHashContextAndStoresWithoutAnotherPOST(_ revision: ResearchAlgorithmRevision) async throws {
        let f = try await fixture(lostReply: true, revision: revision)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let receipts = FileResearchEvidenceReceiptStore(baseURL: f.root)
        let first = try coordinator(f, evidenceReceipts: receipts)
        await #expect(throws: ResearchTransportError.outcomeUnconfirmed) {
            try await first.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        }
        let hash = f.package.request.manifestSHA256
        let journalHashes = try await first.journal.listManifestSHA256s()
        #expect(journalHashes == [hash])
        let durableValue = try await first.journal.load(manifestSHA256: hash)
        let durable = try #require(durableValue)
        let sentContext = await f.server.context
        #expect(durable.context == sentContext)
        #expect(durable.context.manifestSHA256 == hash)
        let savedReceipt = try await receipts.load(manifestSHA256: hash)
        #expect(savedReceipt?.revision == revision)
        #expect(savedReceipt?.selectedRawAssetIDs == f.ids)

        let restarted = try coordinator(f, evidenceReceipts: FileResearchEvidenceReceiptStore(baseURL: f.root))
        let recovered = try await restarted.recoverPersisted(manifestSHA256: hash)
        #expect(recovered.context == durable.context)
        #expect(recovered.latestJob?.state == "COMPLETED")
        let saved = try await restarted.receivePersistedResult(manifestSHA256: hash, library: f.library)
        let savedID = try #require(saved.savedResultID)
        let resultValue = try await restarted.results.load(id: savedID)
        let result = try #require(resultValue)
        #expect(result.resultData == f.bytes)
        #expect(result.request.manifestData == f.package.request.manifestData)
        #expect(result.request.manifestSHA256 == hash)
        #expect(result.request.revision == revision)
        #expect(result.request.rawAssetIDs == Set(f.ids))
        let again = try await coordinator(f, evidenceReceipts: .init(baseURL: f.root))
            .receivePersistedResult(manifestSHA256: hash, library: f.library)
        #expect(again.savedResultID == savedID)
        let requests = await f.server.requests
        #expect(requests.filter { $0.httpMethod == "POST" && $0.url?.path == "/v1/jobs" }.count == 1)
        #expect(requests.dropFirst(2).allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
    }

    @Test(arguments: ["missingReceipt", "changedReceipt", "missingManifest", "missingFrame"], ["recover", "cancel"])
    func unavailablePackageStillAllowsOriginalQueryOrCancelButNotResult(_ damage: String, _ operation: String) async throws {
        let f = try await fixture(revision: .r2)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let receipts = FileResearchEvidenceReceiptStore(baseURL: f.root)
        let c = try coordinator(f, evidenceReceipts: receipts)
        _ = try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        let hash = f.package.request.manifestSHA256
        let receiptPath = evidenceReceiptURL(root: f.root, hash: hash)
        if damage == "missingReceipt" { try FileManager.default.removeItem(at: receiptPath) }
        else if damage == "changedReceipt" { try Data("changed-receipt".utf8).write(to: receiptPath) }
        else if damage == "missingManifest" { try FileManager.default.removeItem(at: f.package.directory.appendingPathComponent("bundle.json")) }
        else {
            let payload = try await f.package.checkedPayload(selectedIDs: f.ids, store: f.library)
            let frame = try #require(payload.parts.dropFirst().first)
            try FileManager.default.removeItem(at: f.package.directory.appendingPathComponent(frame.relativePath))
        }
        let restarted = try coordinator(f, evidenceReceipts: .init(baseURL: f.root))
        if operation == "recover" {
            let state = try await restarted.recoverPersisted(manifestSHA256: hash)
            #expect(state.latestJob?.state == "COMPLETED")
            let before = await f.server.requests.count
            await #expect(throws: (any Error).self) {
                try await restarted.receivePersistedResult(manifestSHA256: hash, library: f.library)
            }
            let after = await f.server.requests.count
            #expect(after == before) // Evidence failed before a result GET.
        } else {
            let state = try await restarted.requestPersistedCancellation(manifestSHA256: hash)
            #expect(state.cancelRequestedLocally)
        }
        let latestValue = try await restarted.journal.load(manifestSHA256: hash)
        let latest = try #require(latestValue)
        #expect(latest.context.manifestSHA256 == hash)
        #expect(latest.savedResultID == nil)
        let requests = await f.server.requests
        #expect(requests.filter { $0.url?.path == "/v1/jobs" && $0.httpMethod == "POST" }.count == 1)
    }

    @Test(arguments: [ResearchAlgorithmRevision.r1, .r2])
    func failedReceiptSaveStopsBeforeClaimAndJobPOST(_ revision: ResearchAlgorithmRevision) async throws {
        let f = try await fixture(revision: revision)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let failing = FileResearchEvidenceReceiptStore(baseURL: f.root, writer: { _, _ in throw CocoaError(.fileWriteOutOfSpace) })
        let c = try coordinator(f, evidenceReceipts: failing)
        await #expect(throws: (any Error).self) {
            try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        }
        let hash = f.package.request.manifestSHA256
        let journal = try await c.journal.load(manifestSHA256: hash)
        let dispatch = try await c.legacyDispatches.load(manifestSHA256: hash)
        #expect(journal == nil)
        #expect(dispatch == nil)
        #expect(await f.server.requests.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
        #expect(await f.server.requests.filter { $0.url?.path == "/v1/jobs" }.isEmpty)
    }

    @Test(arguments: [ResearchAlgorithmRevision.r1, .r2], ["recover", "cancel", "result"])
    func receiptNeverCreatesAClaimWhenJournalIsMissing(_ revision: ResearchAlgorithmRevision, _ operation: String) async throws {
        let f = try await fixture(revision: revision)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let receipts = FileResearchEvidenceReceiptStore(baseURL: f.root)
        _ = try await receipts.save(package: f.package)
        let c = try coordinator(f, evidenceReceipts: receipts)
        let hash = f.package.request.manifestSHA256
        if operation == "recover" {
            await #expect(throws: (any Error).self) { try await c.recoverPersisted(manifestSHA256: hash) }
        } else if operation == "cancel" {
            await #expect(throws: (any Error).self) { try await c.requestPersistedCancellation(manifestSHA256: hash) }
        } else {
            await #expect(throws: (any Error).self) {
                try await c.receivePersistedResult(manifestSHA256: hash, library: f.library)
            }
        }
        #expect(try await c.journal.load(manifestSHA256: hash) == nil)
        #expect(await f.server.requests.isEmpty)
        let receipt = try await receipts.load(manifestSHA256: hash)
        #expect(receipt?.manifestSHA256 == hash)
    }

    @Test func ledgerDeletionWhileResultGETIsInFlightCannotPublish() async throws {
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("RecoveryLedgerRace-" + UUID().uuidString)
        let ledger = base.appendingPathComponent("library/raw-asset-ledger.json")
        let f = try await fixture(root: base, revision: .r2, beforeResultReply: { try writeEmptyLedger(ledger) })
        defer { try? FileManager.default.removeItem(at: f.root) }
        let c = try coordinator(f, evidenceReceipts: .init(baseURL: f.root))
        _ = try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        _ = try await c.recoverPersisted(manifestSHA256: f.package.request.manifestSHA256)
        await #expect(throws: (any Error).self) {
            try await c.receivePersistedResult(manifestSHA256: f.package.request.manifestSHA256, library: f.library)
        }
        let record = try await c.journal.load(manifestSHA256: f.package.request.manifestSHA256)
        #expect(record?.savedResultID == nil)
        #expect(await f.server.requests.filter { $0.url?.path.hasSuffix("/result") == true }.count == 1)
        #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("X02ResearchAttemptsR2V1").path))
    }

    @Test func ledgerDeletionAfterStagingResultCannotLinkItAsAvailable() async throws {
        let f = try await fixture(revision: .r2)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let ledger = f.root.appendingPathComponent("library/raw-asset-ledger.json")
        let adapter = try X02V041ResearchAdapter(revision: .r2)
        let staging = FileResearchAttemptStore(baseURL: f.root, adapter: adapter, writer: { data, url in
            try data.write(to: url, options: .atomic)
            try writeEmptyLedger(ledger)
        })
        let c = try coordinator(f, results: staging, evidenceReceipts: .init(baseURL: f.root))
        _ = try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        _ = try await c.recoverPersisted(manifestSHA256: f.package.request.manifestSHA256)
        await #expect(throws: (any Error).self) {
            try await c.receivePersistedResult(manifestSHA256: f.package.request.manifestSHA256, library: f.library)
        }
        let record = try await c.journal.load(manifestSHA256: f.package.request.manifestSHA256)
        #expect(record?.savedResultID == nil)
        let directory = f.root.appendingPathComponent("X02ResearchAttemptsR2V1")
        let staged = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix("attempt-") }
        #expect(staged.count == 1) // Append-only bytes may remain, but no consumer pointer exists.
        #expect(await f.server.requests.filter { $0.url?.path.hasSuffix("/result") == true }.count == 1)
    }

    @Test(arguments: ["frameHash", "frameBytes"])
    func alteredDurableContextPartsCannotUseReceiptToReachResultGET(_ field: String) async throws {
        let f = try await fixture(revision: .r2)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let c = try coordinator(f, evidenceReceipts: .init(baseURL: f.root))
        _ = try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        _ = try await c.recoverPersisted(manifestSHA256: f.package.request.manifestSHA256)
        let before = await f.server.requests.count
        let journal = f.root.appendingPathComponent("CloudJobAttemptsV1/job-" + f.package.request.manifestSHA256 + ".json")
        var object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: journal)) as? [String: Any])
        var context = try #require(object["context"] as? [String: Any])
        var parts = try #require(context["parts"] as? [[String: Any]])
        let frameIndex = try #require(parts.firstIndex(where: { $0["relative_path"] as? String != "bundle.json" }))
        if field == "frameHash" { parts[frameIndex]["sha256"] = String(repeating: "c", count: 64) }
        else { parts[frameIndex]["byte_count"] = (parts[frameIndex]["byte_count"] as! Int) + 1 }
        context["parts"] = parts; object["context"] = context
        let altered = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        try altered.write(to: journal, options: .atomic)
        await #expect(throws: (any Error).self) {
            try await c.receivePersistedResult(manifestSHA256: f.package.request.manifestSHA256, library: f.library)
        }
        let after = await f.server.requests.count
        #expect(after == before)
        let stillAltered = try Data(contentsOf: journal)
        #expect(stillAltered == altered)
        let receipts = try await c.evidenceReceipts.load(manifestSHA256: f.package.request.manifestSHA256)
        #expect(receipts?.manifestSHA256 == f.package.request.manifestSHA256)
    }

    @Test func journalDiscoveryIsNameOnlyBoundedAndFailClosed() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("JournalDiscovery-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileJobRecoveryStore(baseURL: root)
        #expect(try await store.listManifestSHA256s().isEmpty)
        let directory = root.appendingPathComponent("CloudJobAttemptsV1")
        let hashes = [String(repeating: "1", count: 64), String(repeating: "a", count: 64)]
        for hash in hashes {
            try Data("intentionally-not-decoded".utf8).write(to: directory.appendingPathComponent("job-" + hash + ".json"))
        }
        let found = try await store.listManifestSHA256s()
        #expect(found == hashes.sorted())
    }

    @Test(arguments: ["unexpected", "badHash", "directory", "link", "hardLink", "overflow"])
    func journalDiscoveryRejectsUnknownLinkedOrOversizeInventory(_ mutation: String) async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("JournalDiscoveryBad-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileJobRecoveryStore(baseURL: root)
        _ = try await store.listManifestSHA256s()
        let directory = root.appendingPathComponent("CloudJobAttemptsV1")
        let validHash = String(repeating: "b", count: 64)
        let validName = "job-" + validHash + ".json"
        if mutation == "unexpected" { try Data([1]).write(to: directory.appendingPathComponent("unexpected.txt")) }
        else if mutation == "badHash" { try Data([1]).write(to: directory.appendingPathComponent("job-not-a-hash.json")) }
        else if mutation == "directory" { try FileManager.default.createDirectory(at: directory.appendingPathComponent(validName), withIntermediateDirectories: false) }
        else if mutation == "link" || mutation == "hardLink" {
            let target = root.appendingPathComponent("external.json")
            try Data([1]).write(to: target)
            if mutation == "link" {
                try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent(validName), withDestinationURL: target)
            } else {
                try FileManager.default.linkItem(at: target, to: directory.appendingPathComponent(validName))
            }
        } else {
            for index in 0..<4_096 {
                let hash = String(format: "%064x", index)
                try Data([1]).write(to: directory.appendingPathComponent("job-" + hash + ".json"))
            }
            let atLimit = try await store.listManifestSHA256s()
            #expect(atLimit.count == 4_096)
            try Data([1]).write(to: directory.appendingPathComponent(validName))
        }
        await #expect(throws: (any Error).self) { try await store.listManifestSHA256s() }
    }

    @Test(arguments: ["corrupt", "hardLink"], ["recover", "cancel", "result"])
    func unusableJournalCannotBeRebuiltFromReceipt(_ mutation: String, _ operation: String) async throws {
        let f = try await fixture(revision: .r2)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let c = try coordinator(f)
        _ = try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        let hash = f.package.request.manifestSHA256
        let path = f.root.appendingPathComponent("CloudJobAttemptsV1/job-" + hash + ".json")
        if mutation == "corrupt" {
            try Data("invalid-original-journal".utf8).write(to: path, options: .atomic)
        } else {
            try FileManager.default.linkItem(at: path, to: f.root.appendingPathComponent("linked-journal.json"))
        }
        let before = try Data(contentsOf: path)
        let requestCount = await f.server.requests.count
        let restarted = try coordinator(f)
        await #expect(throws: (any Error).self) {
            switch operation {
            case "recover": _ = try await restarted.recoverPersisted(manifestSHA256: hash)
            case "cancel": _ = try await restarted.requestPersistedCancellation(manifestSHA256: hash)
            default: _ = try await restarted.receivePersistedResult(manifestSHA256: hash, library: f.library)
            }
        }
        let after = try Data(contentsOf: path)
        #expect(after == before)
        #expect(await f.server.requests.count == requestCount)
        #expect(try await restarted.evidenceReceipts.load(manifestSHA256: hash) != nil)
    }

    @Test(arguments: [ResearchAlgorithmRevision.r1, .r2])
    func lostReplyReopenFindsOriginalJobAndStoresResultWithoutAnotherSubmission(_ revision: ResearchAlgorithmRevision) async throws {
        let f = try await fixture(lostReply: true, revision: revision)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let first = try coordinator(f)
        await #expect(throws: ResearchTransportError.outcomeUnconfirmed) {
            try await first.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        }
        let durable = try #require(try await first.journal.load(manifestSHA256: f.package.request.manifestSHA256))
        #expect(durable.latestJob == nil)
        let serverContext = await f.server.context
        #expect(durable.context == serverContext)

        let reopened = try coordinator(f)
        let recovered = try await reopened.recover(request: f.package.request)
        #expect(recovered.context == durable.context)
        #expect(recovered.latestJob?.state == "COMPLETED")
        #expect(recovered.canReceiveResult)
        let saved = try await reopened.receiveResult(request: f.package.request)
        let savedID = try #require(saved.savedResultID)
        #expect(try await reopened.results.load(id: savedID)?.resultData == f.bytes)
        #expect(try await coordinator(f).receiveResult(request: f.package.request).savedResultID == savedID)
        await #expect(throws: ResearchTransportError.alreadySubmitted) {
            try await reopened.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        }
        let requests = await f.server.requests
        #expect(requests.filter { $0.httpMethod == "POST" && $0.url?.path == "/v1/jobs" }.count == 1)
        #expect(requests.dropFirst(2).allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
    }

    @Test func failedFirstJournalSaveSendsNoMedia() async throws {
        let f = try await fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        let journal = FileJobRecoveryStore(baseURL: f.root, writer: { _, _ in throw CocoaError(.fileWriteOutOfSpace) })
        let c = try coordinator(f, journal: journal)
        await #expect(throws: (any Error).self) {
            try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        }
        #expect(await f.server.requests.count == 1)
        #expect(await f.server.requests.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
        #expect(try await journal.load(manifestSHA256: f.package.request.manifestSHA256) == nil)
    }

    @Test func oldClientClaimBlocksNewClientWithoutAnyRequest() async throws {
        let f = try await fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        let c = try coordinator(f)
        try await c.legacyDispatches.claim(f.package.request,
            endpoint: f.authorization.authorizedOrigin.appendingPathComponent("v1/preview"))
        await #expect(throws: ResearchTransportError.alreadySubmitted) {
            try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        }
        #expect(await f.server.requests.isEmpty)
    }

    @Test(arguments: [ResearchAlgorithmRevision.r1, .r2])
    func lostCancelReplyPreservesLocalIntentAndLaterCompletionCanBeReceived(_ revision: ResearchAlgorithmRevision) async throws {
        let f = try await fixture(lostCancel: true, revision: revision)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let c = try coordinator(f)
        _ = try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        await #expect(throws: (any Error).self) { try await c.requestCancellation(request: f.package.request) }
        let reopened = try coordinator(f)
        let state = try #require(try await reopened.journal.load(manifestSHA256: f.package.request.manifestSHA256))
        #expect(state.cancelRequestedLocally && !state.preventedStart)
        #expect(try await reopened.recover(request: f.package.request).canReceiveResult)
        #expect(try await reopened.receiveResult(request: f.package.request).savedResultID != nil)
        #expect(await f.server.requests.filter { $0.httpMethod == "POST" }.count == 2) // submit + explicit cancel
    }

    @Test func oldClientWinningDuringPreflightDoesNotCreateUnsentAttemptMapping() async throws {
        let f = try await fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        let original = try coordinator(f)
        let transport = ResearchHTTPTransport(perform: { request, limit in
            if request.url?.path == "/v1/service-info" {
                try await original.legacyDispatches.claim(f.package.request,
                    endpoint: f.authorization.authorizedOrigin.appendingPathComponent("v1/preview"))
            }
            return try await f.server.perform(request, limit: limit)
        })
        let competing = JobRecoveryCoordinator(client: .init(config: original.client.config,
            authorization: f.authorization, transport: transport), journal: original.journal,
            legacyDispatches: original.legacyDispatches, results: original.results, adapter: original.adapter,
            expectedProvider: original.expectedProvider, expectedModel: original.expectedModel)
        await #expect(throws: ResearchTransportError.alreadySubmitted) {
            try await competing.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        }
        #expect(try await original.journal.load(manifestSHA256: f.package.request.manifestSHA256) == nil)
        #expect(await f.server.requests.count == 1)
        #expect(await f.server.requests.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
    }

    @Test(arguments: [ResearchAlgorithmRevision.r1, .r2])
    func failedLocalResultSaveRetriesOnlyGETAndKeepsOriginalBinding(_ revision: ResearchAlgorithmRevision) async throws {
        let f = try await fixture(revision: revision)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let c = try coordinator(f)
        let first = try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        _ = try await c.recover(request: f.package.request)
        let adapter = try X02V041ResearchAdapter(revision: revision)
        let failing = FileResearchAttemptStore(baseURL: f.root, adapter: adapter,
            writer: { _, _ in throw CocoaError(.fileWriteOutOfSpace) })
        await #expect(throws: (any Error).self) {
            try await coordinator(f, results: failing).receiveResult(request: f.package.request)
        }
        #expect(try await c.journal.load(manifestSHA256: f.package.request.manifestSHA256)?.savedResultID == nil)
        let saved = try await coordinator(f).receiveResult(request: f.package.request)
        #expect(saved.context == first.context && saved.savedResultID != nil)
        #expect(await f.server.requests.filter { $0.httpMethod == "POST" }.count == 1)
    }

    @Test func changedAlgorithmOrPrincipalCannotResumeOldAttempt() async throws {
        let f = try await fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        let c = try coordinator(f)
        _ = try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        let before = await f.server.requests.count
        let changed = try JobServiceAuthorization(authorizedOrigin: f.authorization.authorizedOrigin,
            contractID: f.authorization.contractID, principalID: "another-principal",
            serviceScopeID: f.authorization.serviceScopeID, algorithmSourceSHA256: String(repeating: "d", count: 64),
            processingProfileID: "future-profile", resultSchemaSHA256: f.authorization.resultSchemaSHA256)
        await #expect(throws: ResearchAdmissionError.conflict) {
            try await coordinator(f, authorization: changed).recover(request: f.package.request)
        }
        #expect(await f.server.requests.count == before)
    }

    @Test func wrongModelResultIsNotSavedDespiteMatchingTransportHash() async throws {
        let f = try await fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        let c = try coordinator(f, expectedModel: "different-model")
        _ = try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        _ = try await c.recover(request: f.package.request)
        await #expect(throws: (any Error).self) { try await c.receiveResult(request: f.package.request) }
        #expect(try await c.journal.load(manifestSHA256: f.package.request.manifestSHA256)?.savedResultID == nil)
        #expect(await f.server.requests.filter { $0.httpMethod == "POST" }.count == 1)
    }

    @Test(arguments: ["schema", "provider", "model"])
    func incompatibleAdapterConfigurationStopsBeforePreflightOrClaim(_ variant: String) async throws {
        let f = try await fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        let a = f.authorization
        let auth = try JobServiceAuthorization(authorizedOrigin: a.authorizedOrigin, contractID: a.contractID,
            principalID: a.principalID, serviceScopeID: a.serviceScopeID, algorithmSourceSHA256: a.algorithmSourceSHA256,
            processingProfileID: a.processingProfileID,
            resultSchemaSHA256: variant == "schema" ? String(repeating: "d", count: 64) : a.resultSchemaSHA256)
        let c = try coordinator(f, authorization: auth, expectedProvider: variant == "provider" ? "" : "fixture",
            expectedModel: variant == "model" ? "" : "codex-app-handoff-placeholder-only-r1")
        await #expect(throws: (any Error).self) {
            try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        }
        #expect(await f.server.requests.isEmpty)
        #expect(try await c.journal.load(manifestSHA256: f.package.request.manifestSHA256) == nil)
        #expect(try await c.legacyDispatches.load(manifestSHA256: f.package.request.manifestSHA256) == nil)
    }

    @Test func r2ArchiveIsSeparateAndRejectsCrossVersionBeforeWriting() async throws {
        let f = try await fixture(revision: .r2)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let adapter = try X02V041ResearchAdapter(revision: .r2)
        let attempt = try adapter.admit(resultData: f.bytes, request: f.package.request)
        let r1 = FileResearchAttemptStore(baseURL: f.root, adapter: try .init())
        let r2 = FileResearchAttemptStore(baseURL: f.root, adapter: adapter)
        await #expect(throws: (any Error).self) { try await r1.append(attempt) }
        #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("X02ResearchAttemptsV1").path))
        try await r2.append(attempt)
        try await r2.append(attempt)
        let reopened = FileResearchAttemptStore(baseURL: f.root, adapter: try .init(revision: .r2))
        #expect(try await reopened.load(id: attempt.id)?.resultData == f.bytes)
        #expect(try await r1.load(id: attempt.id) == nil)
        let file = f.root.appendingPathComponent("X02ResearchAttemptsR2V1/attempt-" + attempt.id + ".json")
        var envelope = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(envelope["candidate"] as? String == ResearchAlgorithmRevision.r2.candidate)
        envelope["candidate"] = ResearchAlgorithmRevision.r1.candidate
        let tampered = try JSONSerialization.data(withJSONObject: envelope)
        try tampered.write(to: file)
        await #expect(throws: (any Error).self) { try await reopened.load(id: attempt.id) }
        #expect(try Data(contentsOf: file) == tampered)
    }

    @Test(arguments: ["source", "adapter", "store"])
    func mismatchedR2CompositionSendsNothingAndCreatesNoGuard(_ variant: String) async throws {
        let f = try await fixture(revision: .r2)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let a = f.authorization
        let auth = try JobServiceAuthorization(authorizedOrigin: a.authorizedOrigin, contractID: a.contractID,
            principalID: a.principalID, serviceScopeID: a.serviceScopeID,
            algorithmSourceSHA256: variant == "source" ? String(repeating: "a", count: 64) : a.algorithmSourceSHA256,
            processingProfileID: a.processingProfileID, resultSchemaSHA256: a.resultSchemaSHA256)
        let base = try coordinator(f, authorization: auth)
        let c = JobRecoveryCoordinator(client: base.client, journal: base.journal, legacyDispatches: base.legacyDispatches,
            results: variant == "store" ? .init(baseURL: f.root, adapter: try .init()) : base.results,
            adapter: variant == "adapter" ? try .init() : base.adapter,
            expectedProvider: base.expectedProvider, expectedModel: base.expectedModel)
        await #expect(throws: (any Error).self) {
            try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        }
        #expect(await f.server.requests.isEmpty)
        #expect(try await c.journal.load(manifestSHA256: f.package.request.manifestSHA256) == nil)
        #expect(try await c.legacyDispatches.load(manifestSHA256: f.package.request.manifestSHA256) == nil)
    }

    @Test func r2CannotUseLegacySynchronousSenderAndGuardKeepsTrueCandidate() async throws {
        let f = try await fixture(revision: .r2)
        defer { try? FileManager.default.removeItem(at: f.root) }
        let c = try coordinator(f)
        let legacy = ResearchSubmissionClient(transport: c.client.transport, dispatches: c.legacyDispatches,
            results: c.results, adapter: c.adapter)
        await #expect(throws: (any Error).self) {
            try await legacy.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library,
                configuration: c.client.config)
        }
        #expect(await f.server.requests.isEmpty)
        _ = try await c.submitOnce(package: f.package, selectedIDs: f.ids, library: f.library)
        let guardRecord = try await c.legacyDispatches.load(manifestSHA256: f.package.request.manifestSHA256)
        #expect(guardRecord?.candidate == ResearchAlgorithmRevision.r2.candidate)
    }

    private struct Fixture {
        let root: URL
        let library: FileRawAssetStore
        let package: ResearchEvidencePackage
        let ids: [UUID]
        let authorization: JobServiceAuthorization
        let bytes: Data
        let server: RecoveryServiceFixture
    }
    private func coordinator(_ f: Fixture, journal: FileJobRecoveryStore? = nil,
                             results: FileResearchAttemptStore? = nil, authorization: JobServiceAuthorization? = nil,
                             expectedProvider: String = "fixture",
                             expectedModel: String? = nil,
                             evidenceReceipts: FileResearchEvidenceReceiptStore? = nil) throws -> JobRecoveryCoordinator {
        let adapter = try X02V041ResearchAdapter(revision: f.package.request.revision)
        return .init(client: .init(config: try .init(baseURL: f.authorization.authorizedOrigin,
            bearerToken: "synthetic-never-a-real-secret"), authorization: authorization ?? f.authorization,
            transport: .init(perform: { try await f.server.perform($0, limit: $1) })),
            journal: journal ?? .init(baseURL: f.root), legacyDispatches: .init(baseURL: f.root),
            results: results ?? .init(baseURL: f.root, adapter: adapter), adapter: adapter,
            expectedProvider: expectedProvider,
            expectedModel: expectedModel ?? "codex-app-handoff-placeholder-only-" + f.package.request.revision.rawValue,
            evidenceReceipts: evidenceReceipts)
    }
    private func resource(_ name: String) throws -> Data {
        try Data(contentsOf: #require(Bundle(for: JobRecoveryFixtureBundle.self).url(forResource: name, withExtension: "json")))
    }
    private func fixture(root explicitRoot: URL? = nil, lostReply: Bool = false, lostCancel: Bool = false,
                         revision: ResearchAlgorithmRevision = .r1,
                         beforeResultReply: (@Sendable () throws -> Void)? = nil) async throws -> Fixture {
        let root = explicitRoot ?? FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("JobRecovery-" + UUID().uuidString)
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        var ids: [UUID] = []
        for index in 0..<2 {
            let workspace = try await store.beginImport()
            let data = try await jpeg(index), id = UUID(), date = Date(timeIntervalSince1970: 1_700_000_000)
            let name = "private-original-\(index).jpg"
            try data.write(to: workspace.directory.appendingPathComponent(name))
            let raw = PreparedRawAsset(id: id, source: .photoLibraryTest, kind: .photo, importedAt: date, capturedAt: date,
                captureTimeTrust: .photoLibraryAsset, captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
                sourceAssetIdentifier: nil, location: nil, localDay: LocalDay(date: date, timeZone: .gmt), durationSeconds: nil,
                pixelWidth: 20, pixelHeight: 20, fileSizeBytes: Int64(data.count), contentSHA256: PinnedResearchSchema.digest(data),
                selectionOrder: index, stagedFilename: name)
            let receipt = try await store.commitImport([raw], from: workspace)
            ids.append(try #require(receipt.importedAssets.first).id)
        }
        let package = try await ResearchEvidencePackageBuilder(baseURL: root, store: store, revision: revision).build(selectedIDs: ids)
        let prefix = revision == .r1 ? "X02V041" : "R2"
        let old = try JSONDecoder().decode(ResearchJSONValue.self, from: resource(prefix + "_empty_bundle"))
        let new = try JSONDecoder().decode(ResearchJSONValue.self, from: package.request.manifestData)
        var text = String(decoding: try resource(prefix + "_empty_result"), as: UTF8.self)
        for (before, after) in zip(try old.list("assets"), try new.list("assets")) {
            let oldID = try before.text("asset_id").replacingOccurrences(of: "asset_", with: "")
            let newID = try after.text("asset_id").replacingOccurrences(of: "asset_", with: "")
            text = text.replacingOccurrences(of: oldID, with: newID)
        }
        var body = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        body["session_id"] = package.request.sessionID; body["bundle_manifest_sha256"] = package.request.manifestSHA256
        let bytes = try JSONSerialization.data(withJSONObject: body)
        let authorization = try JobServiceAuthorization(authorizedOrigin: URL(string: "https://fixture.invalid")!,
            contractID: "diary_one_jobs_draft_v0.1", principalID: "fixture-principal", serviceScopeID: "fixture-scope",
            algorithmSourceSHA256: revision.sourceSHA256,
            // This suite rebinds sealed synthetic responses to new synthetic App IDs.
            // It is NOT the BE004 exact-archived-input execution profile or a runner test.
            processingProfileID: revision == .r1 ? "fixture_r1_only" : "app102_r2_rebound_inprocess_fixture_v1",
            resultSchemaSHA256: revision.outputSHA256)
        return .init(root: root, library: store, package: package, ids: ids, authorization: authorization, bytes: bytes,
            server: .init(authorization: authorization, resultBytes: bytes, losesSubmissionReply: lostReply,
                          losesCancelReply: lostCancel, beforeResultReply: beforeResultReply))
    }
    @MainActor private func jpeg(_ index: Int) throws -> Data {
        try #require(UIGraphicsImageRenderer(size: .init(width: 20, height: 20)).image { context in
            (index == 0 ? UIColor.red : UIColor.blue).setFill()
            context.fill(.init(x: 0, y: 0, width: 20, height: 20))
        }.jpegData(compressionQuality: 0.8))
    }

    private func evidenceReceiptURL(root: URL, hash: String) -> URL {
        root.appendingPathComponent("ResearchEvidenceReceiptsV1/receipt-" + hash + ".json")
    }
}

private func writeEmptyLedger(_ url: URL) throws {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(RawAssetLedgerSnapshot.empty).write(to: url, options: .atomic)
}
