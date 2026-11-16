import Foundation
import Testing
import UIKit
@testable import DiaryOneInternal

private actor JobWireTransportFixture {
    private(set) var requests: [URLRequest] = []
    let responses: [ResearchHTTPResponse]
    let fail: Bool
    init(_ responses: [ResearchHTTPResponse] = [], fail: Bool = false) { self.responses = responses; self.fail = fail }
    func perform(_ request: URLRequest, limit: Int) throws -> ResearchHTTPResponse {
        requests.append(request)
        if fail { throw URLError(.networkConnectionLost) }
        guard requests.count <= responses.count else { throw JobServiceError.invalidWire }
        return responses[requests.count - 1]
    }
}

/// APP097: only process-local HTTP replacements and locally generated, non-personal images.
struct JobServiceClientTests {
    private let attemptID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    private let jobID = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    private let source = String(repeating: "a", count: 64)
    private let schema = String(repeating: "b", count: 64)

    @Test(arguments: ["http://example.invalid", "https://a:b@example.invalid", "https://example.invalid/path",
                      "https://example.invalid?key=x", "https://example.invalid#secret", "https://example.invalid:0"])
    func authorizationRejectsUnsafeOrigin(_ value: String) {
        #expect(throws: (any Error).self) { try authorization(origin: value) }
    }

    @Test(arguments: ["", "a\nb", "a\rb", "a b", String(repeating: "x", count: 257)])
    func malformedIdentityRejectedBeforeRequest(_ principal: String) throws {
        #expect(throws: (any Error).self) { try authorization(principal: principal) }
    }

    @Test func effectiveOriginNormalizationAndLowercaseAttemptEncoding() throws {
        let auth = try authorization(origin: "https://EXAMPLE.invalid:443/")
        #expect(auth.authorizedOrigin == URL(string: "https://example.invalid"))
        let data = try JSONEncoder().encode(context(auth: auth))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["client_attempt_id"] as? String == attemptID.uuidString.lowercased())
        #expect(object["prior_attempt_id"] == nil)
        #expect(try JSONDecoder().decode(JobServiceContext.self, from: data) == context(auth: auth))
    }

    @Test func unauthorizedOriginBlocksEveryOperationWithoutCredentialsLeaving() async throws {
        let auth = try authorization(), context = context(auth: auth), mock = JobWireTransportFixture()
        let client = try client(mock, auth: auth, url: "https://different.invalid")
        await #expect(throws: JobServiceError.unauthorizedOrigin) { try await client.preflight() }
        await #expect(throws: JobServiceError.unauthorizedOrigin) { try await client.queryAttempt(context: context) }
        await #expect(throws: JobServiceError.unauthorizedOrigin) { try await client.queryJob(id: jobID, context: context) }
        await #expect(throws: JobServiceError.unauthorizedOrigin) { try await client.result(job: job(context, completed: true), context: context) }
        await #expect(throws: JobServiceError.unauthorizedOrigin) { try await client.cancel(context: context) }
        #expect(await mock.requests.isEmpty)
    }

    @Test(arguments: ["contract_id", "principal_id", "service_scope_id", "algorithm_source_sha256", "accepted_profile_ids"])
    func preflightIdentityMismatchCannotAuthorizeMultipart(_ key: String) async throws {
        var body = try info()
        body[key] = key == "accepted_profile_ids" ? ["other-profile"] : "wrong-identity"
        let mock = JobWireTransportFixture([try response(body)]), client = try client(mock)
        await #expect(throws: JobServiceError.identityMismatch) { try await client.preflight() }
        let sent = await mock.requests
        #expect(sent.count == 1)
        #expect(sent.first?.httpMethod == "GET")
        #expect(sent.first?.httpBody == nil)
        #expect(sent.first?.value(forHTTPHeaderField: "X-Diary-Expected-Principal") == nil)
    }

    @Test func nonAcceptingOrMalformedLimitsDoNotBecomePermit() async throws {
        var closed = try info(); closed["accepting_jobs"] = false
        let closedMock = JobWireTransportFixture([try response(closed)])
        await #expect(throws: JobServiceError.notAccepting) { try await client(closedMock).preflight() }
        var invalid = try info(), limits = try #require(invalid["limits"] as? [String: Any])
        limits["max_assets"] = 0; invalid["limits"] = limits
        let invalidMock = JobWireTransportFixture([try response(invalid)])
        await #expect(throws: (any Error).self) { try await client(invalidMock).preflight() }
    }

    @Test func readAndCancelEndpointsBindExpectedIdentityAndNeverContainMedia() async throws {
        let auth = try authorization(), context = context(auth: auth)
        let accepted = attempt(context), cancelled = attempt(context, state: "CANCELLED", effect: "PREVENTED_START")
        let mock = JobWireTransportFixture([try encodedResponse(accepted), try encodedResponse(job(context)), try encodedResponse(cancelled)])
        let client = try client(mock)
        #expect(try await client.queryAttempt(context: context) == accepted)
        #expect(try await client.queryJob(id: jobID, context: context) == job(context))
        #expect(try await client.cancel(context: context) == cancelled)
        let sent = await mock.requests
        #expect(sent.map { $0.url!.path } == ["/v1/attempts/\(attemptID.uuidString.lowercased())",
            "/v1/jobs/\(jobID.uuidString.lowercased())", "/v1/attempts/\(attemptID.uuidString.lowercased())/cancel"])
        for request in sent {
            #expect(request.value(forHTTPHeaderField: "X-Diary-Expected-Principal") == auth.principalID)
            #expect(request.value(forHTTPHeaderField: "X-Diary-Expected-Scope") == auth.serviceScopeID)
            #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-store")
        }
        #expect(sent[0].httpBody == nil && sent[1].httpBody == nil)
        let cancelData = try #require(sent[2].httpBody)
        let cancelBody = try #require(JSONSerialization.jsonObject(with: cancelData) as? [String: String])
        #expect(Set(cancelBody.keys) == ["contract_id", "principal_id", "service_scope_id"])
    }

    @Test(arguments: ["principal_id", "service_scope_id", "contract_id", "input_manifest_sha256",
                      "algorithm_source_sha256", "processing_profile_id", "client_attempt_id", "job_id"])
    func wrongResponseBindingIsRejected(_ field: String) async throws {
        let context = try context(auth: authorization())
        var object = try dictionary(job(context))
        object[field] = field.hasSuffix("_id") && ["client_attempt_id", "job_id"].contains(field)
            ? UUID().uuidString : "other"
        let mock = JobWireTransportFixture([try response(object)])
        await #expect(throws: (any Error).self) { try await client(mock).queryJob(id: jobID, context: context) }
        #expect(await mock.requests.count == 1)
    }

    @Test(arguments: ["duplicate", "escapedDuplicate", "fraction", "exponent", "boolean", "missing", "extra", "pathID", "unknownState"])
    func malformedAttemptWireIsNotSilentlyCoerced(_ mode: String) async throws {
        let context = try context(auth: authorization())
        var text = String(decoding: try JSONEncoder().encode(attempt(context)), as: UTF8.self)
        switch mode {
        case "duplicate": text = text.replacingOccurrences(of: "\"revision\":2", with: "\"revision\":2,\"revision\":2")
        case "escapedDuplicate": text = text.replacingOccurrences(of: "\"revision\":2", with: "\"revision\":2,\"revis\\u0069on\":2")
        case "fraction": text = text.replacingOccurrences(of: "\"revision\":2", with: "\"revision\":2.0")
        case "exponent": text = text.replacingOccurrences(of: "\"revision\":2", with: "\"revision\":2e0")
        case "boolean": text = text.replacingOccurrences(of: "\"revision\":2", with: "\"revision\":true")
        case "missing":
            var body = try dictionary(attempt(context)); body.removeValue(forKey: "error_code")
            text = String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self)
        case "extra": text = "{\"ignored_field\":true," + text.dropFirst()
        case "pathID": text = text.replacingOccurrences(of: attemptID.uuidString, with: "../wrong")
        default: text = text.replacingOccurrences(of: "ACCEPTED", with: "SOMETHING_NEW")
        }
        let mock = JobWireTransportFixture([.init(status: 200, contentType: "application/json", body: Data(text.utf8))])
        await #expect(throws: (any Error).self) { try await client(mock).queryAttempt(context: context) }
    }

    @Test func completedResultChecksOriginalBytesAndRepeatedReadsNeverSubmit() async throws {
        let context = try context(auth: authorization()), bytes = Data("{\"fixture\":true}".utf8)
        let response = ResearchHTTPResponse(status: 200, contentType: "application/json; charset=utf-8", body: bytes)
        let mock = JobWireTransportFixture([response, response]), client = try client(mock)
        let completed = job(context, completed: true)
        #expect(try await client.result(job: completed, context: context) == bytes)
        #expect(try await client.result(job: completed, context: context) == bytes)
        #expect(await mock.requests.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
    }

    @Test(arguments: ["hash", "short", "long", "type"])
    func corruptedResultNeverBecomesAlgorithmSuccess(_ mode: String) async throws {
        let context = try context(auth: authorization())
        let body = mode == "short" ? Data("{}".utf8) : mode == "long" ? Data(repeating: 32, count: 100)
            : Data("{\"fixture\":null}".utf8)
        let mock = JobWireTransportFixture([.init(status: 200, contentType: mode == "type" ? "text/html" : "application/json", body: body)])
        await #expect(throws: (any Error).self) { try await client(mock).result(job: job(context, completed: true), context: context) }
        #expect(await mock.requests.count == 1)
    }

    @Test(arguments: [301, 307, 401, 404, 409, 410, 429, 503])
    func errorsOrRedirectsNeverCauseAutomaticRetry(_ status: Int) async throws {
        let context = try context(auth: authorization())
        let body: [String: Any] = ["contract_id": context.contractID, "code": "FIXTURE_ERROR", "client_action": "STOP",
                                  "client_attempt_id": NSNull(), "job_id": NSNull()]
        let mock = JobWireTransportFixture([try response(body, status: status)])
        await #expect(throws: (any Error).self) { try await client(mock).queryAttempt(context: context) }
        #expect(await mock.requests.count == 1)
    }

    @Test func lostResponseDoesNotReplayAnyRequest() async throws {
        let context = try context(auth: authorization()), mock = JobWireTransportFixture(fail: true)
        await #expect(throws: (any Error).self) { try await client(mock).queryAttempt(context: context) }
        #expect(await mock.requests.count == 1)
    }

    @Test(arguments: ["manifest", "request_context", "", "bad\r\nheader", "../frame", "a\"b"])
    func outerReservedAndUnsafeFrameNamesRejected(_ id: String) throws {
        let body: [String: Any] = ["assets": [["frames": [["frame_id": id]]]]]
        #expect(throws: JobServiceError.invalidPayload) {
            try JobServiceClient.validateFrameNames(in: JSONSerialization.data(withJSONObject: body))
        }
    }

    @Test func checkedPayloadHasContextFirstAndOneSharedBudget() async throws {
        let fixture = try await payloadFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let auth = try authorization()
        let context = try JobServiceContext.make(authorization: auth, clientAttemptID: attemptID, payload: fixture.payload)
        var queued = try dictionary(job(context)); queued["replayed"] = false
        let mock = JobWireTransportFixture([try response(info()), try response(queued, status: 202)])
        let client = try client(mock), permit = try await client.preflight()
        #expect(try await client.submit(checkedPayload: fixture.payload, context: context, preflight: permit).jobID == jobID)
        let requests = await mock.requests, body = try #require(requests.last?.httpBody)
        let text = String(decoding: body, as: UTF8.self)
        let first = try #require(text.range(of: "name=\"request_context\"")), second = try #require(text.range(of: "name=\"manifest\""))
        #expect(first.lowerBound < second.lowerBound)
        #expect(text.contains(attemptID.uuidString.lowercased()))
        for part in fixture.payload.parts { #expect(body.range(of: part.data) != nil) }
        #expect(requests.last?.value(forHTTPHeaderField: "Content-Length") == String(body.count))
        #expect(!text.contains("private-original"))
        var smallInfo = try info(), limits = try #require(smallInfo["limits"] as? [String: Any])
        limits["max_request_bytes"] = fixture.payload.totalBytes; smallInfo["limits"] = limits
        let smallMock = JobWireTransportFixture([try response(smallInfo)]), smallClient = try self.client(smallMock)
        let smallPermit = try await smallClient.preflight()
        await #expect(throws: (any Error).self) { try await smallClient.submit(checkedPayload: fixture.payload, context: context, preflight: smallPermit) }
        #expect(await smallMock.requests.count == 1)
    }

    @Test func wrongPayloadOrForeignPreflightNeverSendsMultipart() async throws {
        let fixture = try await payloadFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let auth = try authorization()
        let correct = try JobServiceContext.make(authorization: auth, clientAttemptID: attemptID, payload: fixture.payload)
        let mock = JobWireTransportFixture([try response(info())]), client = try client(mock)
        let permit = try await client.preflight()
        await #expect(throws: (any Error).self) {
            try await client.submit(checkedPayload: fixture.payload, context: context(auth: auth), preflight: permit)
        }
        #expect(await mock.requests.count == 1)
        let otherAuth = try authorization(origin: "https://other.invalid")
        let otherMock = JobWireTransportFixture(), other = try self.client(otherMock, auth: otherAuth, url: "https://other.invalid")
        await #expect(throws: JobServiceError.preflightMismatch) {
            try await other.submit(checkedPayload: fixture.payload, context: correct, preflight: permit)
        }
        #expect(await otherMock.requests.isEmpty)
    }

    private func authorization(origin: String = "https://example.invalid", principal: String = "fixture-principal") throws -> JobServiceAuthorization {
        try .init(authorizedOrigin: #require(URL(string: origin)), contractID: "diary_one_jobs_draft_v0.1",
                  principalID: principal, serviceScopeID: "fixture-scope", algorithmSourceSHA256: source,
                  processingProfileID: "fixture_r1_no_model_v1", resultSchemaSHA256: schema)
    }
    private func context(auth: JobServiceAuthorization) -> JobServiceContext {
        .init(contractID: auth.contractID, principalID: auth.principalID, serviceScopeID: auth.serviceScopeID,
              clientAttemptID: attemptID, algorithmSourceSHA256: auth.algorithmSourceSHA256,
              processingProfileID: auth.processingProfileID, manifestSHA256: String(repeating: "c", count: 64),
              parts: [.init(relativePath: "bundle.json", sha256: String(repeating: "c", count: 64), byteCount: 10)])
    }
    private func attempt(_ context: JobServiceContext, state: String = "ACCEPTED", effect: String = "NONE") -> JobServiceAttempt {
        .init(contractID: context.contractID, principalID: context.principalID, serviceScopeID: context.serviceScopeID,
              clientAttemptID: context.clientAttemptID, revision: 2, admissionState: state,
              jobID: jobID, cancelRequested: effect != "NONE", cancelEffect: effect, errorCode: nil)
    }
    private func job(_ context: JobServiceContext, completed: Bool = false) -> JobServiceJob {
        let result = Data("{\"fixture\":true}".utf8)
        return .init(contractID: context.contractID, principalID: context.principalID, serviceScopeID: context.serviceScopeID,
                     jobID: jobID, clientAttemptID: context.clientAttemptID, revision: completed ? 3 : 1,
                     state: completed ? "COMPLETED" : "QUEUED", inputManifestSHA256: context.manifestSHA256,
                     algorithmSourceSHA256: context.algorithmSourceSHA256, processingProfileID: context.processingProfileID,
                     externalEffectState: completed ? "POSSIBLY_INCURRED" : "NOT_STARTED", cancelRequested: false,
                     cancelEffect: "NONE", result: completed ? .init(sha256: PinnedResearchSchema.digest(result), byteCount: result.count, schemaSHA256: schema) : nil,
                     errorCode: nil)
    }
    private func client(_ mock: JobWireTransportFixture, auth: JobServiceAuthorization? = nil,
                        url: String = "https://example.invalid") throws -> JobServiceClient {
        .init(config: try .init(baseURL: #require(URL(string: url)), bearerToken: "fixture-not-a-real-token"),
              authorization: try auth ?? authorization(), transport: .init(perform: { try await mock.perform($0, limit: $1) }))
    }
    private func info() throws -> [String: Any] {
        let auth = try authorization()
        return ["contract_id": auth.contractID, "principal_id": auth.principalID, "service_scope_id": auth.serviceScopeID,
                "deployment_id": "fixture-deployment", "algorithm_source_sha256": auth.algorithmSourceSHA256,
                "accepted_profile_ids": [auth.processingProfileID], "accepting_jobs": true,
                "limits": ["max_request_bytes": 1_000_000, "max_request_context_bytes": 65_536, "max_manifest_bytes": 100_000,
                           "max_result_bytes": 1_000_000, "max_assets": 2, "max_frames": 2, "max_queued_jobs": 1]]
    }
    private func dictionary<T: Encodable>(_ value: T) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }
    private func encodedResponse<T: Encodable>(_ value: T) throws -> ResearchHTTPResponse {
        .init(status: 200, contentType: "application/json", body: try JSONEncoder().encode(value))
    }
    private func response(_ object: [String: Any], status: Int = 200) throws -> ResearchHTTPResponse {
        .init(status: status, contentType: "application/json", body: try JSONSerialization.data(withJSONObject: object))
    }
    private func payloadFixture() async throws -> (root: URL, payload: ResearchEvidencePayload) {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("JobWire-" + UUID().uuidString)
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library")), workspace = try await store.beginImport()
        let data = try await syntheticJPEG(), id = UUID(), date = Date(timeIntervalSince1970: 1_700_000_000)
        let filename = "private-original.jpg"
        try data.write(to: workspace.directory.appendingPathComponent(filename))
        let raw = PreparedRawAsset(id: id, source: .photoLibraryTest, kind: .photo, importedAt: date, capturedAt: date,
            captureTimeTrust: .photoLibraryAsset, captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
            sourceAssetIdentifier: nil, location: nil, localDay: LocalDay(date: date, timeZone: .gmt), durationSeconds: nil,
            pixelWidth: 20, pixelHeight: 20, fileSizeBytes: Int64(data.count), contentSHA256: PinnedResearchSchema.digest(data),
            selectionOrder: 0, stagedFilename: filename)
        _ = try await store.commitImport([raw], from: workspace)
        let package = try await ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: [id])
        return (root, try await package.checkedPayload(selectedIDs: [id], store: store))
    }
    @MainActor private func syntheticJPEG() throws -> Data {
        let image = UIGraphicsImageRenderer(size: .init(width: 20, height: 20)).image { context in
            UIColor.orange.setFill(); context.fill(.init(x: 0, y: 0, width: 20, height: 20))
        }
        return try #require(image.jpegData(compressionQuality: 0.8))
    }
}
