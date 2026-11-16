import Foundation
import Testing
import UIKit
@testable import DiaryOneInternal

private final class V02LimitsFixtureBundle: NSObject {}

private actor V02LimitsReplay {
    let responses: [ResearchHTTPResponse]
    private(set) var requests: [URLRequest] = []
    init(_ responses: [ResearchHTTPResponse] = []) { self.responses = responses }
    func perform(_ request: URLRequest, limit: Int) throws -> ResearchHTTPResponse {
        requests.append(request)
        guard requests.count <= responses.count else { throw JobServiceError.invalidWire }
        return responses[requests.count - 1]
    }
}

/// APP105: raw shared V0.2 cases plus explicit capacity-boundary variants.
/// Boundary uploads use newly generated synthetic images and a separate mock
/// profile; they do not prove admission by the BE005 exact-input fixture worker.
struct JobServiceV02LimitsTests {
    static let negativeNames = ["missing_limit", "extra_limit", "old_four_limits", "old_seven_limits",
        "old_contract", "zero", "negative", "string_integer", "boolean_integer", "oversize_integer",
        "manifest_above_input", "input_above_request", "context_above_request", "queued_above_active",
        "duplicate_profile", "empty_profiles", "invalid_hash", "extra_top_field", "decimal_integer",
        "exponent_integer", "duplicate_json_key"]
    static let limitKeys = ["max_request_bytes", "max_request_context_bytes", "max_manifest_bytes",
        "max_input_bytes", "max_result_bytes", "max_assets", "max_frames", "max_queued_jobs", "max_active_attempts"]
    private let oneMiB = 1_024 * 1_024

    @Test func sharedPositiveAndCaseInventoryAreConsumedWithoutReencoding() async throws {
        let cases = try json(raw("V02ServiceInfo_cases"))
        let names = try cases.list("invalid").map { try $0.text("case_id") }
        #expect(names == Self.negativeNames)
        let replay = V02LimitsReplay([response(try raw("V02ServiceInfo_valid"))])
        _ = try await client(replay).preflight()
        let requests = await replay.requests
        #expect(requests.count == 1)
        #expect(requests.first?.httpMethod == "GET" && requests.first?.httpBody == nil)
    }

    @Test(arguments: negativeNames)
    func sharedRawNegativeCannotProduceAPreflightPermit(_ name: String) async throws {
        // Never decode/re-encode: duplicate keys, 1.0 and 1e0 are test evidence.
        let replay = V02LimitsReplay([response(try raw("V02ServiceInfo_invalid_" + name))])
        await #expect(throws: (any Error).self) { try await client(replay).preflight() }
        let requests = await replay.requests
        #expect(requests.count == 1)
        #expect(requests.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
    }

    @Test(arguments: [1, Int(Int32.max)])
    func inclusiveNumericEndpointsAreValidWithoutExpandingLocalCaps(_ endpoint: Int) async throws {
        let values = Dictionary(uniqueKeysWithValues: Self.limitKeys.map { ($0, endpoint) })
        let auth = try authorization(bound: endpoint)
        let replay = V02LimitsReplay([response(try variant(limits: values))])
        _ = try await client(replay, authorization: auth).preflight()
        #expect(await replay.requests.count == 1)
    }

    @Test(arguments: limitKeys)
    func everyLimitRejectsZeroNegativeAndAboveInt32(_ key: String) async throws {
        for value in [0, -1, Int(Int32.max) + 1] {
            let replay = V02LimitsReplay([response(try variant(limits: [key: value]))])
            await #expect(throws: (any Error).self) { try await client(replay).preflight() }
            #expect(await replay.requests.count == 1)
        }
    }

    @Test(arguments: ["principal_id", "service_scope_id", "accepted_profile_ids", "deployment_id"])
    func v02IdentifiersUseTheSharedAscii128Contract(_ key: String) async throws {
        for text in ["has.dot", "has space", String(repeating: "a", count: 129), "用户名"] {
            var body = try dictionary(raw("V02ServiceInfo_valid"))
            body[key] = key == "accepted_profile_ids" ? ["be005_r2_v163_fixture_v1", text] : text
            let replay = V02LimitsReplay([response(try JSONSerialization.data(withJSONObject: body))])
            await #expect(throws: (any Error).self) { try await client(replay).preflight() }
            #expect(await replay.requests.count == 1)
        }
        // The allowed 128-character endpoint is not accidentally capped at 127.
        var valid = try dictionary(raw("V02ServiceInfo_valid"))
        valid["deployment_id"] = String(repeating: "a", count: 128)
        let replay = V02LimitsReplay([response(try JSONSerialization.data(withJSONObject: valid))])
        _ = try await client(replay).preflight()
    }

    @Test func unknownContractAndMissingV02BoundRejectBeforeAnyRequest() async throws {
        let valid = try authorization()
        let original = try JSONEncoder().encode(valid)
        for unknown in ["diary_one_jobs_draft_v0.3", "diary_one_jobs_draft_v0.2 ", "unknown"] {
            var object = try dictionary(original)
            object["contractID"] = unknown
            let bytes = try JSONSerialization.data(withJSONObject: object)
            let decoded = try JSONDecoder().decode(JobServiceAuthorization.self, from: bytes)
            let replay = V02LimitsReplay()
            await #expect(throws: JobServiceError.invalidWire) { try await client(replay, authorization: decoded).preflight() }
            #expect(await replay.requests.isEmpty)
        }
        var missing = try dictionary(original)
        missing.removeValue(forKey: "profileMaxResultBytes")
        let missingBytes = try JSONSerialization.data(withJSONObject: missing)
        let decoded = try JSONDecoder().decode(JobServiceAuthorization.self, from: missingBytes)
        #expect(decoded.profileMaxResultBytes == nil)
        #expect(throws: JobServiceError.invalidWire) { try decoded.validate() }
        let replay = V02LimitsReplay()
        await #expect(throws: JobServiceError.invalidWire) { try await client(replay, authorization: decoded).preflight() }
        #expect(await replay.requests.isEmpty)
        for bad in [nil, 0, -1, Int(Int32.max) + 1] as [Int?] {
            #expect(throws: JobServiceError.invalidWire) { try authorization(bound: bad) }
        }
    }

    @Test func originalProfileLimitSurvivesJournalReopenAndChangedPreflight() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let auth = try authorization(), context = context(auth)
        let roundtrip = try JSONDecoder().decode(JobServiceAuthorization.self, from: JSONEncoder().encode(auth))
        #expect(roundtrip == auth)
        #expect(roundtrip.profileMaxResultBytes == oneMiB)
        let store = FileJobRecoveryStore(baseURL: root)
        _ = try await store.claim(authorization: auth, context: context)
        let originalJob = completed(context, schema: auth.resultSchemaSHA256, byteCount: oneMiB)
        _ = try await store.accept(originalJob, manifestSHA256: context.manifestSHA256)
        let reopened = FileJobRecoveryStore(baseURL: root)
        let originalValue = try await reopened.load(manifestSHA256: context.manifestSHA256)
        let original = try #require(originalValue)
        #expect(original.schemaVersion == 2)
        #expect(original.authorization == auth)
        #expect(original.authorization.profileMaxResultBytes == oneMiB)
        for changedBound in [oneMiB - 1, oneMiB + 1] {
            let replay = V02LimitsReplay([response(try variant(limits: ["max_result_bytes": changedBound]))])
            await #expect(throws: JobServiceError.identityMismatch) {
                try await client(replay, authorization: original.authorization).preflight()
            }
            let after = try await reopened.load(manifestSHA256: context.manifestSHA256)
            #expect(after == original)
            #expect(await replay.requests.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
        }
        // The current server's larger allowance cannot validate a result under
        // the original execution profile or cause a GET of its bytes.
        let oversized = completed(context, schema: auth.resultSchemaSHA256, byteCount: oneMiB + 1)
        let replay = V02LimitsReplay()
        await #expect(throws: JobServiceError.invalidWire) {
            try await client(replay, authorization: original.authorization).result(job: oversized, context: context)
        }
        #expect(await replay.requests.isEmpty)
        await #expect(throws: JobServiceError.invalidWire) {
            try await reopened.accept(oversized, manifestSHA256: context.manifestSHA256)
        }
        let afterRejectedJob = try await reopened.load(manifestSHA256: context.manifestSHA256)
        #expect(afterRejectedJob == original)
    }

    @Test func exactProfileBoundResultCanBeReadAndLocalTwelveMiBCapStillApplies() async throws {
        let auth = try authorization(), c = context(auth)
        let bytes = Data("{}".utf8) + Data(repeating: 32, count: oneMiB - 2)
        let job = completed(c, schema: auth.resultSchemaSHA256, byteCount: bytes.count,
                            sha: PinnedResearchSchema.digest(bytes))
        let replay = V02LimitsReplay([response(bytes)])
        let returned = try await client(replay, authorization: auth).result(job: job, context: c)
        #expect(returned == bytes)
        #expect(await replay.requests.count == 1)
        let large = try authorization(bound: Int(Int32.max)), largeContext = context(large)
        try completed(largeContext, schema: large.resultSchemaSHA256, byteCount: 12 * oneMiB).validate(context: largeContext, authorization: large)
        #expect(throws: JobServiceError.invalidWire) {
            try completed(largeContext, schema: large.resultSchemaSHA256, byteCount: 12 * oneMiB + 1).validate(context: largeContext, authorization: large)
        }
    }

    @Test func changedClientLimitCannotRecoverAnOriginalBackendJournal() async throws {
        let f = try BE005OriginalExchange("visible"), root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileJobRecoveryStore(baseURL: root)
        let original = try await store.claim(authorization: f.authorization, context: f.context)
        let old = f.authorization, bound = try #require(old.profileMaxResultBytes)
        let changed = try JobServiceAuthorization(authorizedOrigin: old.authorizedOrigin, contractID: old.contractID,
            principalID: old.principalID, serviceScopeID: old.serviceScopeID, algorithmSourceSHA256: old.algorithmSourceSHA256,
            processingProfileID: old.processingProfileID, resultSchemaSHA256: old.resultSchemaSHA256,
            profileMaxResultBytes: bound + 1)
        let replay = V02LimitsReplay()
        let changedClient = try client(replay, authorization: changed)
        let coordinator = try f.coordinator(client: changedClient, root: root)
        await #expect(throws: ResearchAdmissionError.conflict) { try await coordinator.recover(request: f.request) }
        #expect(await replay.requests.isEmpty)
        let reopened = try await FileJobRecoveryStore(baseURL: root).load(manifestSHA256: f.context.manifestSHA256)
        #expect(reopened == original)
        #expect(reopened?.context == f.context)
        #expect(reopened?.authorization == f.authorization)
    }

    @Test func legacyV01MissingBoundReopensAsNilAndKeepsItsOriginalHardCap() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let old = try authorization(contract: JobServiceValidation.contractV01, bound: nil)
        var object = try dictionary(JSONEncoder().encode(old))
        object.removeValue(forKey: "profileMaxResultBytes")
        let encodedWithoutField = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(JobServiceAuthorization.self, from: encodedWithoutField)
        try decoded.validate()
        #expect(decoded.profileMaxResultBytes == nil)
        let c = context(decoded), store = FileJobRecoveryStore(baseURL: root)
        _ = try await store.claim(authorization: decoded, context: c)
        let boundary = completed(c, schema: decoded.resultSchemaSHA256, byteCount: 12 * oneMiB)
        _ = try await store.accept(boundary, manifestSHA256: c.manifestSHA256)
        let reopenedValue = try await FileJobRecoveryStore(baseURL: root).load(manifestSHA256: c.manifestSHA256)
        let reopened = try #require(reopenedValue)
        #expect(reopened.schemaVersion == 1)
        #expect(reopened.authorization.profileMaxResultBytes == nil)
        #expect(reopened.authorization == old)
        #expect(throws: JobServiceError.invalidWire) {
            try completed(c, schema: old.resultSchemaSHA256, byteCount: 12 * oneMiB + 1).validate(context: c, authorization: old)
        }
    }

    @Test(arguments: ["v02_missing_bound", "v02_schema_one", "v01_nil_schema_two", "v01_bound_schema_one"])
    func persistedProfileSemanticsCannotBeDowngradedOrGuessed(_ variant: String) async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let old = variant.hasPrefix("v01")
        let bound: Int? = variant == "v01_nil_schema_two" ? nil : oneMiB
        let auth = try authorization(contract: old ? JobServiceValidation.contractV01 : JobServiceValidation.contractV02, bound: bound)
        let c = context(auth), store = FileJobRecoveryStore(baseURL: root)
        let original = try await store.claim(authorization: auth, context: c)
        #expect(original.schemaVersion == (bound == nil ? 1 : 2))
        let originalReopened = try await FileJobRecoveryStore(baseURL: root).load(manifestSHA256: c.manifestSHA256)
        #expect(originalReopened == original)
        let file = root.appendingPathComponent("CloudJobAttemptsV1/job-" + c.manifestSHA256 + ".json")
        var object = try dictionary(Data(contentsOf: file))
        if variant == "v02_missing_bound" {
            var authorizationObject = try #require(object["authorization"] as? [String: Any])
            authorizationObject.removeValue(forKey: "profileMaxResultBytes")
            object["authorization"] = authorizationObject
        } else { object["schemaVersion"] = variant == "v01_nil_schema_two" ? 2 : 1 }
        let tampered = try JSONSerialization.data(withJSONObject: object)
        try tampered.write(to: file)
        await #expect(throws: (any Error).self) {
            try await FileJobRecoveryStore(baseURL: root).load(manifestSHA256: c.manifestSHA256)
        }
        #expect(try Data(contentsOf: file) == tampered)
    }

    @Test(arguments: ["input", "manifest", "context", "assets", "frames", "multipart"])
    func exactCapacitySucceedsAndOneLessRejectsBeforePost(_ metric: String) async throws {
        let f = try await payloadFixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        let auth = try authorization(profile: "app105_capacity_boundary_fixture_v1")
        let c = try JobServiceContext.make(authorization: auth, clientAttemptID: UUID(), payload: f.payload)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let contextBytes = try encoder.encode(c)
        let assetCount = f.payload.request.rawAssetIDs.count
        let frameCount = f.payload.parts.count - 1
        // Measure one real serialized submission using its actual posted bytes.
        let baseline = try variant(limits: [:], profile: auth.processingProfileID)
        let queued = queuedReply(c, schema: auth.resultSchemaSHA256)
        let baselineReplay = V02LimitsReplay([response(baseline), try response(JSONEncoder().encode(queued), status: 202)])
        let baseClient = try client(baselineReplay, authorization: auth)
        let permit = try await baseClient.preflight()
        _ = try await baseClient.submit(checkedPayload: f.payload, context: c, preflight: permit)
        let baselineRequests = await baselineReplay.requests
        let posted = try #require(baselineRequests.last?.httpBody)
        #expect(baselineRequests.filter { $0.httpMethod == "POST" }.count == 1)
        #expect(posted.count > f.payload.totalBytes + contextBytes.count)
        #expect(baselineRequests.last?.value(forHTTPHeaderField: "Content-Length") == String(posted.count))
        let field: String, exact: Int
        switch metric {
        case "input": field = "max_input_bytes"; exact = f.payload.totalBytes
        case "manifest": field = "max_manifest_bytes"; exact = f.payload.request.manifestData.count
        case "context": field = "max_request_context_bytes"; exact = contextBytes.count
        case "assets": field = "max_assets"; exact = assetCount
        case "frames": field = "max_frames"; exact = frameCount
        default: field = "max_request_bytes"; exact = posted.count
        }
        for delta in [0, -1] {
            var values = [field: exact + delta]
            // Preserve the shared relationships while independently measuring
            // input and MIME overhead. No bytes/assets are removed to fit.
            values["max_manifest_bytes"] = metric == "manifest" ? exact + delta : f.payload.request.manifestData.count
            if metric == "multipart" { values["max_input_bytes"] = f.payload.totalBytes }
            let info = try variant(limits: values, profile: auth.processingProfileID)
            let replay = V02LimitsReplay([response(info), try response(JSONEncoder().encode(queued), status: 202)])
            let active = try client(replay, authorization: auth)
            let newPermit = try await active.preflight()
            if delta == 0 {
                _ = try await active.submit(checkedPayload: f.payload, context: c, preflight: newPermit)
                let sent = await replay.requests
                #expect(sent.count == 2 && sent.last?.httpMethod == "POST")
                #expect(sent.last?.httpBody?.count == posted.count)
            } else {
                await #expect(throws: (any Error).self) { try await active.submit(checkedPayload: f.payload, context: c, preflight: newPermit) }
                let sent = await replay.requests
                #expect(sent.count == 1 && sent.first?.httpMethod == "GET")
            }
        }
    }

    private func raw(_ name: String) throws -> Data {
        let url = try #require(Bundle(for: V02LimitsFixtureBundle.self).url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }
    private func json(_ data: Data) throws -> ResearchJSONValue { try JSONDecoder().decode(ResearchJSONValue.self, from: data) }
    private func dictionary(_ data: Data) throws -> [String: Any] { try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]) }
    private func response(_ data: Data, status: Int = 200) -> ResearchHTTPResponse { .init(status: status, contentType: "application/json", body: data) }
    private func variant(limits: [String: Int], profile: String? = nil) throws -> Data {
        var body = try dictionary(raw("V02ServiceInfo_valid"))
        var values = try #require(body["limits"] as? [String: Any])
        for (key, value) in limits { values[key] = value }
        body["limits"] = values
        if let profile { body["accepted_profile_ids"] = [profile] }
        return try JSONSerialization.data(withJSONObject: body)
    }
    private func authorization(contract: String = JobServiceValidation.contractV02, bound: Int? = 1_024 * 1_024,
                               profile: String = "be005_r2_v163_fixture_v1") throws -> JobServiceAuthorization {
        try .init(authorizedOrigin: URL(string: "https://v02-limits-fixture.invalid")!, contractID: contract,
            principalID: "be005-fixture-principal-001", serviceScopeID: "be005-r2-fixture-scope-001",
            algorithmSourceSHA256: ResearchAlgorithmRevision.r2.sourceSHA256, processingProfileID: profile,
            resultSchemaSHA256: ResearchAlgorithmRevision.r2.outputSHA256, profileMaxResultBytes: bound)
    }
    private func client(_ replay: V02LimitsReplay, authorization explicit: JobServiceAuthorization? = nil) throws -> JobServiceClient {
        let auth = try explicit ?? authorization()
        return .init(config: try .init(baseURL: auth.authorizedOrigin, bearerToken: "synthetic-v02-not-a-real-secret"),
            authorization: auth, transport: .init(perform: { try await replay.perform($0, limit: $1) }))
    }
    private func context(_ auth: JobServiceAuthorization) -> JobServiceContext {
        let bytes = Data("{}".utf8), sha = PinnedResearchSchema.digest(bytes)
        return .init(contractID: auth.contractID, principalID: auth.principalID, serviceScopeID: auth.serviceScopeID,
            clientAttemptID: UUID(), algorithmSourceSHA256: auth.algorithmSourceSHA256,
            processingProfileID: auth.processingProfileID, manifestSHA256: sha,
            parts: [.init(relativePath: "bundle.json", sha256: sha, byteCount: bytes.count)])
    }
    private func completed(_ c: JobServiceContext, schema: String, byteCount: Int, sha: String = String(repeating: "b", count: 64)) -> JobServiceJob {
        .init(contractID: c.contractID, principalID: c.principalID, serviceScopeID: c.serviceScopeID,
            jobID: UUID(), clientAttemptID: c.clientAttemptID, revision: 2, state: "COMPLETED",
            inputManifestSHA256: c.manifestSHA256, algorithmSourceSHA256: c.algorithmSourceSHA256,
            processingProfileID: c.processingProfileID, externalEffectState: "POSSIBLY_INCURRED",
            cancelRequested: false, cancelEffect: "NONE", result: .init(sha256: sha, byteCount: byteCount, schemaSHA256: schema), errorCode: nil)
    }
    private struct QueuedReply: Encodable { let contract_id: String; let principal_id: String; let service_scope_id: String
        let job_id: UUID; let client_attempt_id: UUID; let revision = 1; let state = "QUEUED"
        let input_manifest_sha256: String; let algorithm_source_sha256: String; let processing_profile_id: String
        let external_effect_state = "NOT_STARTED"; let cancel_requested = false; let cancel_effect = "NONE"
        let result: String? = nil; let error_code: String? = nil; let replayed = false
        // Optional result and error fields must be explicit JSON null on the wire.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(contract_id, forKey: .contract_id); try c.encode(principal_id, forKey: .principal_id)
            try c.encode(service_scope_id, forKey: .service_scope_id); try c.encode(job_id, forKey: .job_id)
            try c.encode(client_attempt_id, forKey: .client_attempt_id); try c.encode(revision, forKey: .revision)
            try c.encode(state, forKey: .state); try c.encode(input_manifest_sha256, forKey: .input_manifest_sha256)
            try c.encode(algorithm_source_sha256, forKey: .algorithm_source_sha256); try c.encode(processing_profile_id, forKey: .processing_profile_id)
            try c.encode(external_effect_state, forKey: .external_effect_state); try c.encode(cancel_requested, forKey: .cancel_requested)
            try c.encode(cancel_effect, forKey: .cancel_effect); try c.encode(result, forKey: .result)
            try c.encode(error_code, forKey: .error_code); try c.encode(replayed, forKey: .replayed)
        }
        enum Keys: String, CodingKey { case contract_id, principal_id, service_scope_id, job_id, client_attempt_id, revision, state
            case input_manifest_sha256, algorithm_source_sha256, processing_profile_id, external_effect_state, cancel_requested, cancel_effect, result, error_code, replayed }
    }
    private func queuedReply(_ c: JobServiceContext, schema: String) -> QueuedReply {
        .init(contract_id: c.contractID, principal_id: c.principalID, service_scope_id: c.serviceScopeID, job_id: UUID(),
              client_attempt_id: c.clientAttemptID, input_manifest_sha256: c.manifestSHA256,
              algorithm_source_sha256: c.algorithmSourceSHA256, processing_profile_id: c.processingProfileID)
    }
    private func payloadFixture() async throws -> (root: URL, payload: ResearchEvidencePayload) {
        let root = temporaryDirectory(), store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        var ids: [UUID] = []
        for index in 0..<2 {
            let workspace = try await store.beginImport(), bytes = try await jpeg(index), id = UUID()
            let name = "synthetic-original-\(index).jpg", date = Date(timeIntervalSince1970: 1_700_000_000)
            try bytes.write(to: workspace.directory.appendingPathComponent(name))
            let raw = PreparedRawAsset(id: id, source: .photoLibraryTest, kind: .photo, importedAt: date, capturedAt: date,
                captureTimeTrust: .photoLibraryAsset, captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
                sourceAssetIdentifier: nil, location: nil, localDay: LocalDay(date: date, timeZone: .gmt), durationSeconds: nil,
                pixelWidth: 20, pixelHeight: 20, fileSizeBytes: Int64(bytes.count), contentSHA256: PinnedResearchSchema.digest(bytes),
                selectionOrder: index, stagedFilename: name)
            _ = try await store.commitImport([raw], from: workspace); ids.append(id)
        }
        let package = try await ResearchEvidencePackageBuilder(baseURL: root, store: store, revision: .r2).build(selectedIDs: ids)
        return (root, try await package.checkedPayload(selectedIDs: ids, store: store))
    }
    @MainActor private func jpeg(_ index: Int) throws -> Data {
        let image = UIGraphicsImageRenderer(size: .init(width: 20, height: 20)).image { c in
            (index == 0 ? UIColor.orange : UIColor.blue).setFill(); c.fill(.init(x: 0, y: 0, width: 20, height: 20))
        }
        return try #require(image.jpegData(compressionQuality: 0.8))
    }
    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("V02Limits-" + UUID().uuidString)
    }
}
