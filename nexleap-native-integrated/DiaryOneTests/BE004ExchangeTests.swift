import Foundation
import Testing
@testable import DiaryOneInternal

private final class BE004FixtureBundle: NSObject {}

private struct BE004Reply: Sendable {
    let path: String
    let response: ResearchHTTPResponse
}

/// Strict process-local GET replay. JSON envelope bodies are serialized from the
/// archived exchange object, not represented as an HTTP capture. Result bytes
/// always come from the separate archived result.json, never its descriptor.
private actor BE004GetReplay {
    let replies: [BE004Reply]
    private(set) var requests: [URLRequest] = []
    init(_ replies: [BE004Reply]) { self.replies = replies }

    func perform(_ request: URLRequest, limit: Int) throws -> ResearchHTTPResponse {
        requests.append(request)
        guard request.httpMethod == "GET", request.httpBody == nil,
              request.url?.scheme == "https", request.url?.host == "be004-fixture.invalid",
              requests.count <= replies.count else { throw JobServiceError.invalidWire }
        let reply = replies[requests.count - 1]
        guard request.url?.path == reply.path else { throw JobServiceError.invalidWire }
        // Do not truncate a bad reply to its declared limit; public client code
        // must reject the discrepancy and leave the saved result untouched.
        return reply.response
    }
}

/// APP103: restores already-persisted submissions using unmodified BE004
/// identities. This is not a fresh-submit, upload, listener, live model or UI test.
struct BE004ExchangeTests {
    static let cases = ["visible", "partial_delivery", "all_copy_blocked", "partial_perception_blocked",
                        "all_perception_blocked", "empty", "highlight", "fallback", "soft_length_retained"]

    @Test func allThirtyEightJSONResourcesMatchTheSealedInventoryAndProfile() throws {
        let manifestData = try resource("BE004_manifest")
        let profileData = try resource("BE004_profile")
        #expect(PinnedResearchSchema.digest(manifestData) == "630c36b6679317a7eee3c1e50a7cbf299b1edce663e69d0a1edec49bf3e05069")
        #expect(PinnedResearchSchema.digest(profileData) == "6a31b385ce10eb5eb682039e14d06aea7f98437a9b924389f03ce821a91c23e7")
        let manifest = try json(manifestData), profile = try json(profileData)
        #expect(try manifest.integer("scenario_count") == 9)
        #expect(manifest["not_http_capture"] == .bool(true))
        #expect(manifest["not_phone_test"] == .bool(true))
        #expect(manifest["network_listener"] == .bool(false))
        #expect(try manifest.integer("real_model_calls") == 0)
        #expect(profile["processing_profile_id"] == .string("be004_r2_v163_fixture_v1"))
        #expect(profile["algorithm_source_sha256"] == .string(ResearchAlgorithmRevision.r2.sourceSHA256))
        #expect(profile["input_schema_sha256"] == .string(ResearchAlgorithmRevision.r2.inputSHA256))
        #expect(profile["result_schema_sha256"] == .string(ResearchAlgorithmRevision.r2.outputSHA256))
        let allowed = try profile.list("allowed_scenarios").compactMap(\.string)
        #expect(allowed == Self.cases)
        var count = 2
        for name in Self.cases {
            for kind in ["bundle", "context", "result", "exchange"] {
                _ = try checkedResource(name: name, kind: kind, manifest: manifest)
                count += 1
            }
        }
        #expect(count == 38)
        // JPEGs are listed by the original inventory but are deliberately not
        // copied, opened or sent by this GET-only recovery slice.
    }

    @Test(arguments: cases)
    func originalBackendJobRecoversReceivesAndReopensWithoutPost(_ name: String) async throws {
        let f = try fixture(name)
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let replies = try recoveryReplies(f) + recoveryReplies(f, resultKey: "result_get_after_store_reopen")
        let replay = BE004GetReplay(replies)
        let journal = FileJobRecoveryStore(baseURL: root)
        // Seed exactly the context already exported by BE004. This records the
        // premise of recovery, not evidence that the App submitted its POST.
        let initial = try await journal.claim(authorization: f.authorization, context: f.context)
        #expect(initial.context == f.context)
        #expect(initial.latestAttempt == nil && initial.latestJob == nil && initial.savedResultID == nil)
        let c = try coordinator(f, root: root, replay: replay)
        let recovered = try await c.recover(request: f.request)
        #expect(recovered.context == f.context)
        #expect(recovered.latestAttempt?.clientAttemptID == f.context.clientAttemptID)
        #expect(recovered.latestJob?.jobID == f.jobID)
        #expect(recovered.latestJob?.state == "COMPLETED")
        // Receiving a raw completed Job does not mean its diagnostic content is
        // visible or its semantic/quality status has been accepted.
        #expect(recovered.canReceiveResult)
        let saved = try await c.receiveResult(request: f.request)
        let savedID = try #require(saved.savedResultID)
        let reopenedStore = FileResearchAttemptStore(baseURL: root, adapter: try .init(revision: .r2))
        let loadedValue = try await reopenedStore.load(id: savedID)
        let attempt = try #require(loadedValue)
        #expect(attempt.request.manifestData == f.manifestData)
        #expect(attempt.resultData == f.resultData)
        #expect(attempt.request.revision == .r2)
        let expectedRunID = try f.exchange.text("result_run_id")
        #expect(attempt.runID == expectedRunID)
        let state = try f.exchange.required("algorithm_state")
        let expectedSemantic = try state.text("semantic_day_state")
        let expectedDelivery = try state.text("delivery_state")
        let expectedCoverage = try state.text("coverage_status")
        #expect(attempt.semanticState == expectedSemantic)
        #expect(attempt.deliveryState == expectedDelivery)
        #expect(attempt.coverageState == expectedCoverage)
        let visibleCount = ["visible": 2, "partial_delivery": 1, "highlight": 1,
                            "fallback": 1, "soft_length_retained": 1][name] ?? 0
        #expect(attempt.visibleItems.count == visibleCount)
        if name == "partial_delivery" { #expect(attempt.deliveryState == "READY_WITH_ITEM_BLOCKS") }
        if name == "partial_perception_blocked" {
            #expect(attempt.items.count == 2)
            #expect(attempt.visibleItems.isEmpty)
            #expect(attempt.deliveryState == "PIPELINE_BLOCKED")
        }
        if name == "empty" { #expect(attempt.deliveryState == "NO_GROUNDED_MEMORY") }
        if name == "soft_length_retained" {
            let item = try #require(attempt.visibleItems.first)
            #expect(item.text.unicodeScalars.count > 24)
        }
        let resultFile = root.appendingPathComponent("X02ResearchAttemptsR2V1/attempt-" + savedID + ".json")
        let envelope = try json(Data(contentsOf: resultFile))
        #expect(envelope["candidate"] == .string(ResearchAlgorithmRevision.r2.candidate))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("X02ResearchAttemptsV1").path))

        // New coordinator and stores emulate App reopening; the original UUID,
        // manifest binding and raw saved bytes remain unchanged after more GETs.
        let reopened = try coordinator(f, root: root, replay: replay)
        let recoveredAgain = try await reopened.recover(request: f.request)
        #expect(recoveredAgain.savedResultID == savedID)
        #expect(recoveredAgain.context == f.context)
        #expect(recoveredAgain.authorization == f.authorization)
        let savedAgain = try await reopened.receiveResult(request: f.request)
        #expect(savedAgain.savedResultID == savedID)
        let loadedAgainValue = try await reopened.results.load(id: savedID)
        let loadedAgain = try #require(loadedAgainValue)
        #expect(loadedAgain.resultData == f.resultData)
        #expect(loadedAgain.request.manifestData == f.manifestData)
        let sent = await replay.requests
        #expect(sent.count == 6)
        #expect(sent.map { $0.url!.path } == replies.map(\.path))
        assertGETOnly(sent, context: f.context)
    }

    @Test(arguments: cases)
    func originalFourKeyPreflightIsExplicitlyRejectedWithoutPost(_ name: String) async throws {
        let f = try fixture(name)
        let info = try f.exchange.required("service_info").required("body")
        let limits = try info.required("limits")
        #expect(Set(limits.object!.keys) == ["max_active_attempts", "max_context_bytes", "max_input_bytes", "max_result_bytes"])
        let reply = try envelopeReply(f, key: "service_info", path: "/v1/service-info")
        let replay = BE004GetReplay([reply])
        let client = try client(f, replay: replay)
        // This expected rejection records the current contract gap. Do not add
        // missing App limit fields to the fixture or fabricate a preflight permit.
        do {
            _ = try await client.preflight()
            Issue.record("BE004 four-key limits unexpectedly authorized a fresh submission")
        } catch DecodingError.keyNotFound(let key, _) {
            #expect(key.stringValue == "max_request_bytes")
        } catch {
            Issue.record("Preflight failed for an unexpected reason: \(error)")
        }
        let sent = await replay.requests
        #expect(sent.count == 1)
        #expect(sent.first?.url?.path == "/v1/service-info")
        assertGETOnly(sent, context: nil)
    }

    @Test(arguments: ["attempt_principal", "job_profile", "job_id"])
    func wrongBackendIdentityDoesNotSaveOrRebindTheOriginalJob(_ variant: String) async throws {
        let f = try fixture("visible")
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let attemptReply = try envelopeReply(f, key: "attempt", path: f.attemptPath)
        let jobReply = try envelopeReply(f, key: "completed_job", path: f.jobPath)
        let replies: [BE004Reply]
        if variant == "attempt_principal" {
            replies = [try replacing(attemptReply, key: "principal_id", with: "not-the-original-principal")]
        } else {
            let key = variant == "job_profile" ? "processing_profile_id" : "job_id"
            let value = variant == "job_profile" ? "not-the-original-profile" : "11111111-1111-4111-8111-111111111111"
            replies = [attemptReply, try replacing(jobReply, key: key, with: value)]
        }
        let replay = BE004GetReplay(replies), c = try coordinator(f, root: root, replay: replay)
        _ = try await c.journal.claim(authorization: f.authorization, context: f.context)
        await #expect(throws: JobServiceError.identityMismatch) { try await c.recover(request: f.request) }
        let currentValue = try await c.journal.load(manifestSHA256: f.context.manifestSHA256)
        let current = try #require(currentValue)
        #expect(current.context == f.context)
        #expect(current.authorization == f.authorization)
        #expect(current.latestJob == nil && current.savedResultID == nil)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("X02ResearchAttemptsR2V1").path))
        let sent = await replay.requests
        #expect(sent.count == replies.count)
        assertGETOnly(sent, context: f.context)
    }

    @Test(arguments: ["changed_byte", "extra_whitespace", "descriptor_not_result"])
    func changedRawResultCannotBecomeSavedContent(_ variant: String) async throws {
        let f = try fixture("visible")
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        var bytes = f.resultData
        if variant == "changed_byte" {
            let index = try #require(bytes.firstIndex(of: 32))
            bytes[index] = 9 // Same byte count, different exact SHA, still JSON whitespace.
        } else if variant == "extra_whitespace" { bytes.append(10) }
        else { bytes = try JSONEncoder().encode(f.exchange.required("result_get").required("body")) }
        let normal = try recoveryReplies(f)
        let resultReply = BE004Reply(path: f.jobPath + "/result",
            response: .init(status: 200, contentType: "application/json", body: bytes))
        let replay = BE004GetReplay(Array(normal.prefix(2)) + [resultReply])
        let c = try coordinator(f, root: root, replay: replay)
        _ = try await c.journal.claim(authorization: f.authorization, context: f.context)
        _ = try await c.recover(request: f.request)
        await #expect(throws: (any Error).self) { try await c.receiveResult(request: f.request) }
        let currentValue = try await c.journal.load(manifestSHA256: f.context.manifestSHA256)
        let current = try #require(currentValue)
        #expect(current.context == f.context)
        #expect(current.latestJob?.jobID == f.jobID)
        #expect(current.savedResultID == nil)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("X02ResearchAttemptsR2V1").path))
        let sent = await replay.requests
        #expect(sent.count == 3)
        assertGETOnly(sent, context: f.context)
    }

    private struct Fixture {
        let manifestData: Data
        let resultData: Data
        let exchange: ResearchJSONValue
        let context: JobServiceContext
        let authorization: JobServiceAuthorization
        let request: ResearchRequestSnapshot
        let jobID: UUID
        var attemptPath: String { "/v1/attempts/" + context.clientAttemptID.uuidString.lowercased() }
        var jobPath: String { "/v1/jobs/" + jobID.uuidString.lowercased() }
    }

    private func fixture(_ name: String) throws -> Fixture {
        let inventory = try json(resource("BE004_manifest"))
        let profile = try json(resource("BE004_profile"))
        let manifest = try checkedResource(name: name, kind: "bundle", manifest: inventory)
        let contextBytes = try checkedResource(name: name, kind: "context", manifest: inventory)
        let result = try checkedResource(name: name, kind: "result", manifest: inventory)
        let exchange = try json(checkedResource(name: name, kind: "exchange", manifest: inventory))
        let context = try JSONDecoder().decode(JobServiceContext.self, from: contextBytes)
        let authorization = try JobServiceAuthorization(authorizedOrigin: URL(string: "https://be004-fixture.invalid")!,
            contractID: context.contractID, principalID: context.principalID, serviceScopeID: context.serviceScopeID,
            algorithmSourceSHA256: context.algorithmSourceSHA256, processingProfileID: context.processingProfileID,
            resultSchemaSHA256: profile.text("result_schema_sha256"))
        try context.validate(authorization: authorization)
        let expectedContext = try json(contextBytes)
        #expect(exchange["request_context"] == expectedContext)
        #expect(exchange["request_context_sha256"] == .string(PinnedResearchSchema.digest(contextBytes)))
        #expect(context.manifestSHA256 == PinnedResearchSchema.digest(manifest))
        #expect(context.algorithmSourceSHA256 == ResearchAlgorithmRevision.r2.sourceSHA256)
        #expect(context.processingProfileID == "be004_r2_v163_fixture_v1")
        #expect(exchange["raw_result_reencoded"] == .bool(false))
        #expect(exchange["user_media_used"] == .bool(false))
        #expect(exchange["same_input_job_execution_attestation"] == .bool(false))
        let completed = try exchange.required("completed_job").required("body")
        let idText = try completed.text("job_id")
        let jobID = try #require(UUID(uuidString: idText))
        let bundle = try json(manifest)
        let ids = try Set(bundle.list("assets").map { try X02V041ResearchAdapter.assetUUID($0.text("asset_id")) })
        let request = try X02V041ResearchAdapter(revision: .r2).prepareRequest(manifestData: manifest, expectedRawAssetIDs: ids)
        return .init(manifestData: manifest, resultData: result, exchange: exchange, context: context,
                     authorization: authorization, request: request, jobID: jobID)
    }

    private func coordinator(_ f: Fixture, root: URL, replay: BE004GetReplay) throws -> JobRecoveryCoordinator {
        let adapter = try X02V041ResearchAdapter(revision: .r2)
        return .init(client: try client(f, replay: replay), journal: .init(baseURL: root),
            legacyDispatches: .init(baseURL: root), results: .init(baseURL: root, adapter: adapter), adapter: adapter,
            expectedProvider: "fixture", expectedModel: "codex-app-handoff-placeholder-only-r2")
    }

    private func client(_ f: Fixture, replay: BE004GetReplay) throws -> JobServiceClient {
        .init(config: try .init(baseURL: f.authorization.authorizedOrigin, bearerToken: "be004-synthetic-not-a-real-secret"),
            authorization: f.authorization, transport: .init(perform: { try await replay.perform($0, limit: $1) }))
    }

    private func recoveryReplies(_ f: Fixture, resultKey: String = "result_get") throws -> [BE004Reply] {
        let raw = try f.exchange.required(resultKey)
        let descriptor = try raw.required("body")
        #expect(descriptor["sha256"] == .string(PinnedResearchSchema.digest(f.resultData)))
        #expect(try descriptor.integer("byte_count") == f.resultData.count)
        let resultReply = BE004Reply(path: f.jobPath + "/result", response: .init(status: try raw.integer("status"),
            contentType: try raw.required("headers").text("Content-Type"), body: f.resultData))
        return try [envelopeReply(f, key: "attempt", path: f.attemptPath),
                    envelopeReply(f, key: "completed_job", path: f.jobPath), resultReply]
    }

    private func envelopeReply(_ f: Fixture, key: String, path: String) throws -> BE004Reply {
        let archived = try f.exchange.required(key)
        return try .init(path: path, response: .init(status: archived.integer("status"), contentType: "application/json",
            body: JSONEncoder().encode(archived.required("body"))))
    }

    private func replacing(_ reply: BE004Reply, key: String, with value: String) throws -> BE004Reply {
        let original = try json(reply.response.body)
        var object = try #require(original.object)
        object[key] = .string(value)
        return .init(path: reply.path, response: .init(status: reply.response.status, contentType: reply.response.contentType,
            body: try JSONEncoder().encode(ResearchJSONValue.object(object))))
    }

    private func assertGETOnly(_ requests: [URLRequest], context: JobServiceContext?) {
        for request in requests {
            #expect(request.httpMethod == "GET" && request.httpBody == nil)
            #expect(request.url?.scheme == "https" && request.url?.host == "be004-fixture.invalid")
            #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-store")
            #expect(request.value(forHTTPHeaderField: "X-Diary-Expected-Principal") == context?.principalID)
            #expect(request.value(forHTTPHeaderField: "X-Diary-Expected-Scope") == context?.serviceScopeID)
        }
    }

    private func checkedResource(name: String, kind: String, manifest: ResearchJSONValue) throws -> Data {
        let path = name + "/" + kind + ".json"
        let entries = try manifest.list("files")
        let entry = try #require(entries.first { $0["path"] == .string(path) })
        let bytes = try resource("BE004_" + name + "_" + kind)
        let sha = try entry.text("sha256"), count = try entry.integer("bytes")
        guard PinnedResearchSchema.digest(bytes) == sha, bytes.count == count else {
            throw ResearchAdmissionError.invalid("BE004 archived fixture bytes changed")
        }
        return bytes
    }

    private func resource(_ name: String) throws -> Data {
        let url = try #require(Bundle(for: BE004FixtureBundle.self).url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }
    private func json(_ data: Data) throws -> ResearchJSONValue { try JSONDecoder().decode(ResearchJSONValue.self, from: data) }
    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("BE004Exchange-" + UUID().uuidString)
    }
}
