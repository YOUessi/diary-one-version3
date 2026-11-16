import Foundation
import Testing
@testable import DiaryOneInternal

/// APP105: the real App GET client consumes the backend's sealed response bytes.
/// These tests seed an already-known durable context. They neither upload media
/// nor prove App POST serialization, HTTP/TLS, model quality, or phone execution.
struct BE005ExchangeTests {
    @Test func copiedJSONSubsetIsByteExactAndProvenanceClaimsStayBounded() throws {
        let manifestData = try BE005FixtureSupport.raw("BE005_manifest")
        let profileData = try BE005FixtureSupport.raw("BE005_profile")
        let sharedManifestData = try BE005FixtureSupport.raw("V02ServiceInfo_manifest")
        #expect(PinnedResearchSchema.digest(manifestData) == "6b7fc4e6c31bf348d00edc7031cdc18eb62bb22977c14e6882e8067268e1afe9")
        #expect(PinnedResearchSchema.digest(profileData) == "4c64b0eb3150a0a107a440df607b7be0c13c9bb6eab6ef77091e2233a5c7d7d0")
        #expect(PinnedResearchSchema.digest(sharedManifestData) == "c052d1f1bee86ba86ff81a6b2a1c8495a8e3a62671e4ff562d74a7f171a1ac6b")
        let manifest = try BE005FixtureSupport.object("BE005_manifest")
        let profile = try BE005FixtureSupport.object("BE005_profile")
        let scenarioCount = try manifest.integer("scenario_count"), realCalls = try manifest.integer("real_model_calls")
        #expect(scenarioCount == 9)
        #expect(realCalls == 0)
        #expect(manifest["not_http_capture"] == .bool(true))
        #expect(manifest["not_phone_test"] == .bool(true))
        #expect(manifest["network_listener"] == .bool(false))
        #expect(manifest["user_media_used"] == .bool(false))
        #expect(manifest["raw_results_reencoded"] == .bool(false))
        #expect(manifest["production_ready"] == .bool(false))
        #expect(manifest["quality_accepted"] == .bool(false))
        let sourceHash = try manifest.text("source_sha256"), schemaHash = try manifest.text("result_schema_sha256")
        let profileLimit = try profile.required("limits").integer("max_result_bytes")
        let contractID = try profile.text("contract_id"), profileID = try profile.text("processing_profile_id")
        #expect(sourceHash == ResearchAlgorithmRevision.r2.sourceSHA256)
        #expect(schemaHash == ResearchAlgorithmRevision.r2.outputSHA256)
        #expect(profileLimit == 1_048_576)
        #expect(contractID == "diary_one_jobs_draft_v0.2")
        #expect(profileID == "be005_r2_v163_fixture_v1")
        let scenarios = try manifest.list("scenarios")
        let scenarioNames = try scenarios.map { try $0.text("scenario") }
        #expect(scenarioNames == BE005FixtureSupport.scenarios)

        // The full backend manifest includes JPEG/multipart and a handoff receipt.
        // This deliberately copied subset is exactly nine scenarios x 11 JSONs.
        let selected = try manifest.list("files").filter { item in
            let path = try item.text("path")
            return path.hasSuffix(".json") && path.contains("/")
        }
        #expect(selected.count == 99)
        var names = Set<String>()
        for item in selected {
            let path = try item.text("path")
            let name = try BE005FixtureSupport.resourceForExchangePath(path)
            #expect(names.insert(name).inserted)
            let bytes = try BE005FixtureSupport.raw(name)
            let expectedBytes = try item.integer("bytes"), expectedHash = try item.text("sha256")
            #expect(bytes.count == expectedBytes)
            #expect(PinnedResearchSchema.digest(bytes) == expectedHash)
        }
        let shared = try BE005FixtureSupport.object("V02ServiceInfo_manifest")
        let sharedFiles = try shared.list("files")
        #expect(sharedFiles.count == 24)
        for item in sharedFiles {
            let name = try BE005FixtureSupport.resourceForSharedPath(item.text("path"))
            let bytes = try BE005FixtureSupport.raw(name)
            let expectedBytes = try item.integer("bytes"), expectedHash = try item.text("sha256")
            #expect(bytes.count == expectedBytes)
            #expect(PinnedResearchSchema.digest(bytes) == expectedHash)
        }
        #expect(selected.count + sharedFiles.count + 3 == 126)

        // Check all 63 archived wire response files against their receipt hashes
        // and parsed bodies. Runtime responses below still use their raw Data.
        for name in BE005FixtureSupport.scenarios {
            let fixture = try BE005OriginalExchange(name)
            let archivedName = try fixture.exchange.text("scenario")
            #expect(archivedName == name)
            #expect(fixture.exchange["raw_result_reencoded"] == .bool(false))
            #expect(fixture.exchange["same_input_job_execution_attestation"] == .bool(false))
            #expect(fixture.exchange["not_http_capture"] == .bool(true))
            #expect(fixture.exchange["store_reopened_in_process"] == .bool(true))
            let dispatches = try fixture.exchange.integer("synthetic_dispatches"), calls = try fixture.exchange.integer("real_model_calls")
            let archivedContext = try fixture.exchange.required("request_context")
            let parsedContext = try JSONDecoder().decode(ResearchJSONValue.self, from: fixture.contextBytes)
            #expect(dispatches == 1)
            #expect(calls == 0)
            #expect(archivedContext == parsedContext)
            #expect(fixture.contextBytes.last != 10) // Original context has no EOF newline.
            #expect(fixture.resultBytes.last == 10) // Original worker result ends in one LF.
            #expect(!fixture.resultBytes.suffix(2).elementsEqual([10, 10]))
            for responseName in BE005FixtureSupport.responseNames {
                let response = try fixture.response(responseName)
                let receipt = try fixture.exchange.required(responseName)
                let status = try receipt.integer("status"), cacheControl = try receipt.required("headers").text("Cache-Control")
                let parsedResponse = try JSONDecoder().decode(ResearchJSONValue.self, from: response.body)
                let archivedBody = try receipt.required("body")
                #expect(response.status == status)
                #expect(response.contentType == "application/json")
                #expect(cacheControl == "no-store")
                #expect(parsedResponse == archivedBody)
            }
        }
    }

    @Test(arguments: BE005FixtureSupport.scenarios)
    func originalGETExchangesRecoverAcrossReopenAndRetainRawResult(_ name: String) async throws {
        let fixture = try BE005OriginalExchange(name)
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let attemptPath = "v1/attempts/" + fixture.context.clientAttemptID.uuidString.lowercased()
        let jobPath = "v1/jobs/" + fixture.jobID.uuidString.lowercased()
        let transport = BE005RecordedGETTransport([
            .init(path: "v1/service-info", response: try fixture.response("service_info")),
            .init(path: attemptPath, response: try fixture.response("attempt")),
            .init(path: jobPath, response: try fixture.response("queued_job")),
            .init(path: attemptPath, response: try fixture.response("attempt")),
            .init(path: jobPath, response: try fixture.response("completed_job")),
            .init(path: jobPath + "/result", response: try fixture.response("result_get")),
            .init(path: jobPath + "/result", response: try fixture.response("result_get_after_store_reopen"))
        ])
        let client = try fixture.client(transport)
        _ = try await client.preflight()

        // Only a test seed of the ORIGINAL backend-exported attempt/context.
        // No new UUID, rewritten manifest, substitute frame, or App POST occurs.
        let initialStore = FileJobRecoveryStore(baseURL: root)
        let claimed = try await initialStore.claim(authorization: fixture.authorization, context: fixture.context)
        #expect(claimed.schemaVersion == 2)
        #expect(claimed.context == fixture.context)
        #expect(claimed.authorization.profileMaxResultBytes == 1_048_576)
        let firstCoordinator = try fixture.coordinator(client: client, root: root)
        let queued = try await firstCoordinator.recover(request: fixture.request)
        #expect(queued.latestJob?.state == "QUEUED")
        #expect(queued.latestJob?.jobID == fixture.jobID)
        #expect(queued.context.clientAttemptID == fixture.context.clientAttemptID)
        #expect(queued.savedResultID == nil)

        let reopenedStore = FileJobRecoveryStore(baseURL: root)
        let reopened = try await reopenedStore.load(manifestSHA256: fixture.request.manifestSHA256)
        #expect(reopened == queued)
        let reopenedCoordinator = try fixture.coordinator(client: client, root: root)
        let completed = try await reopenedCoordinator.recover(request: fixture.request)
        #expect(completed.latestJob?.state == "COMPLETED")
        #expect(completed.latestJob?.result?.sha256 == PinnedResearchSchema.digest(fixture.resultBytes))
        #expect(completed.latestJob?.result?.byteCount == fixture.resultBytes.count)
        #expect(completed.context == fixture.context)
        #expect(completed.authorization == fixture.authorization)
        #expect(completed.canReceiveResult)
        let received = try await reopenedCoordinator.receiveResult(request: fixture.request)
        let savedID = try #require(received.savedResultID)
        let results = FileResearchAttemptStore(baseURL: root, adapter: fixture.adapter)
        let loadedValue = try await results.load(id: savedID)
        let loaded = try #require(loadedValue)
        #expect(loaded.resultData == fixture.resultBytes)
        #expect(loaded.request.manifestData == fixture.request.manifestData)
        #expect(loaded.request.rawAssetIDs == fixture.request.rawAssetIDs)
        let expectedRunID = try fixture.exchange.text("result_run_id")
        #expect(loaded.runID == expectedRunID)
        #expect(loaded.request.revision == .r2)
        let state = try fixture.exchange.required("algorithm_state")
        let semanticState = try state.text("semantic_day_state"), deliveryState = try state.text("delivery_state")
        let coverageState = try state.text("coverage_status")
        #expect(loaded.semanticState == semanticState)
        #expect(loaded.deliveryState == deliveryState)
        #expect(loaded.coverageState == coverageState)
        let expectedVisible = ["visible": 2, "partial_delivery": 1, "highlight": 1, "fallback": 1, "soft_length_retained": 1][name] ?? 0
        #expect(loaded.visibleItems.count == expectedVisible)
        let rawResult = try JSONDecoder().decode(ResearchJSONValue.self, from: loaded.resultData)
        #expect(rawResult["timeline_date"] == .null)
        #expect(rawResult["timeline_basis"] == .string("SYNTHETIC_SEQUENCE_ONLY"))
        let provider = try rawResult.required("trace").text("provider"), model = try rawResult.required("trace").text("model")
        #expect(provider == "fixture")
        #expect(model == "codex-app-handoff-placeholder-only-r2")

        let secondReopen = try fixture.coordinator(client: client, root: root)
        let again = try await secondReopen.receiveResult(request: fixture.request)
        #expect(again.savedResultID == savedID)
        #expect(again.context == fixture.context)
        #expect(again.latestJob?.jobID == fixture.jobID)
        let finalResults = FileResearchAttemptStore(baseURL: root, adapter: fixture.adapter)
        let finalValue = try await finalResults.load(id: savedID)
        #expect(finalValue?.resultData == fixture.resultBytes)
        #expect(finalValue?.request.manifestData == fixture.request.manifestData)
        let finalJournal = try await FileJobRecoveryStore(baseURL: root).load(manifestSHA256: fixture.request.manifestSHA256)
        #expect(finalJournal?.schemaVersion == 2)
        #expect(finalJournal?.authorization.profileMaxResultBytes == 1_048_576)
        try await assertGETOnly(transport, expectedCount: 7, fixture: fixture)
        let limits = await transport.responseLimits
        #expect(Array(limits.prefix(5)) == Array(repeating: 64 * 1_024, count: 5))
        #expect(Array(limits.suffix(2)) == [fixture.resultBytes.count, fixture.resultBytes.count])
    }

    @Test(arguments: BE005FixtureSupport.scenarios)
    func queuedLocalGateAndOriginalNotReadyErrorNeverRetry(_ name: String) async throws {
        let fixture = try BE005OriginalExchange(name)
        let jobPath = "v1/jobs/" + fixture.jobID.uuidString.lowercased()
        let transport = BE005RecordedGETTransport([
            .init(path: "v1/service-info", response: try fixture.response("service_info")),
            .init(path: jobPath, response: try fixture.response("queued_job")),
            .init(path: jobPath, response: try fixture.response("completed_job")),
            .init(path: jobPath + "/result", response: try fixture.response("result_not_ready"))
        ])
        let client = try fixture.client(transport)
        _ = try await client.preflight()
        let queued = try await client.queryJob(id: fixture.jobID, context: fixture.context)
        await #expect(throws: JobServiceError.invalidWire) { try await client.result(job: queued, context: fixture.context) }
        let countBefore = await transport.requests.count
        #expect(countBefore == 2)
        let completed = try await client.queryJob(id: fixture.jobID, context: fixture.context)
        // Exercise the original saved 409 response with a locally available
        // completed descriptor. This is a decoder error-path test, not a claim
        // that the backend export observed this artificial response ordering.
        await #expect(throws: JobServiceError.server(status: 409, code: "RESULT_NOT_READY", action: "QUERY_JOB")) {
            try await client.result(job: completed, context: fixture.context)
        }
        try await assertGETOnly(transport, expectedCount: 4, fixture: fixture)
    }

    @Test(arguments: BE005FixtureSupport.scenarios, ["attempt", "job", "result"])
    func anotherOriginalExchangeCannotBeReboundToThisAttempt(_ name: String, _ part: String) async throws {
        let fixture = try BE005OriginalExchange(name)
        let index = try #require(BE005FixtureSupport.scenarios.firstIndex(of: name))
        let otherName = BE005FixtureSupport.scenarios[(index + 1) % BE005FixtureSupport.scenarios.count]
        let other = try BE005OriginalExchange(otherName)
        let attemptPath = "v1/attempts/" + fixture.context.clientAttemptID.uuidString.lowercased()
        let jobPath = "v1/jobs/" + fixture.jobID.uuidString.lowercased()
        let step: BE005GETStep
        if part == "attempt" { step = .init(path: attemptPath, response: try other.response("attempt")) }
        else if part == "job" { step = .init(path: jobPath, response: try other.response("completed_job")) }
        else { step = .init(path: jobPath + "/result", response: try other.response("result_get")) }
        let transport = BE005RecordedGETTransport([step])
        let client = try fixture.client(transport)
        if part == "attempt" {
            await #expect(throws: JobServiceError.identityMismatch) { try await client.queryAttempt(context: fixture.context) }
        } else if part == "job" {
            await #expect(throws: JobServiceError.identityMismatch) { try await client.queryJob(id: fixture.jobID, context: fixture.context) }
        } else {
            let completedData = try fixture.response("completed_job").body
            let completed = try JSONDecoder().decode(JobServiceJob.self, from: completedData)
            try completed.validate(context: fixture.context, authorization: fixture.authorization)
            await #expect(throws: (any Error).self) { try await client.result(job: completed, context: fixture.context) }
        }
        #expect(fixture.context.clientAttemptID != other.context.clientAttemptID)
        #expect(fixture.request.manifestSHA256 != other.request.manifestSHA256)
        try await assertGETOnly(transport, expectedCount: 1, fixture: fixture)
    }

    private func temporary() -> URL {
        FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("BE005ExchangeTests-" + UUID().uuidString)
    }

    private func assertGETOnly(_ transport: BE005RecordedGETTransport, expectedCount: Int, fixture: BE005OriginalExchange) async throws {
        let requests = await transport.requests
        #expect(requests.count == expectedCount)
        for request in requests {
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil)
            #expect(request.httpBodyStream == nil)
            #expect(request.url?.scheme == "https")
            #expect(request.url?.host == "be005-fixture.invalid")
            #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-store")
            if request.url?.path != "/v1/service-info" {
                #expect(request.value(forHTTPHeaderField: "X-Diary-Expected-Principal") == fixture.context.principalID)
                #expect(request.value(forHTTPHeaderField: "X-Diary-Expected-Scope") == fixture.context.serviceScopeID)
            }
        }
    }
}
