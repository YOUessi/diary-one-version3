import Foundation
import Testing
import UIKit
@testable import DiaryOneInternal

private final class ResearchSubmissionFixtureBundle: NSObject {}

private actor ResearchMockHTTP {
    var requests: [URLRequest] = []
    let health: Data
    let reply: ResearchHTTPResponse
    let failure: Int
    init(health: Data, reply: ResearchHTTPResponse, failure: Int = 0) {
        self.health = health; self.reply = reply; self.failure = failure
    }
    func perform(_ request: URLRequest, limit: Int) async throws -> ResearchHTTPResponse {
        requests.append(request)
        if request.httpMethod == "GET" { return .init(status: 200, contentType: "application/json", body: health) }
        if failure == 1 { throw URLError(.timedOut) }
        if failure == 2 { throw CancellationError() }
        if failure == 3 { throw URLError(.networkConnectionLost) }
        return reply
    }
    var posts: Int { requests.filter { $0.httpMethod == "POST" }.count }
}

struct ResearchSubmissionTests {
    @Test(arguments: ["http://example.invalid", "https://a:b@example.invalid", "https://example.invalid/prefix",
                      "https://example.invalid?key=secret", "https://example.invalid#fragment", "https://example.invalid:0"])
    func unsafeEndpointIsRejected(_ value: String) throws {
        #expect(throws: ResearchTransportError.configuration) {
            try ResearchServiceConfiguration(baseURL: #require(URL(string: value)), bearerToken: "test")
        }
    }

    @Test(arguments: ["", "hello\nInjected: x", "a b", "你好", String(repeating: "x", count: 4097)])
    func invalidTokenIsRejected(_ value: String) {
        #expect(throws: ResearchTransportError.configuration) { try configuration(token: value) }
    }

    @Test func exactHandedOffHealthAdmitsOnlyAsContractCompatibility() throws {
        let admitted = try ResearchServiceHealth.admit(.init(status: 200, contentType: "application/json; charset=utf-8", body: health()))
        #expect(admitted.maximumAssets == 240)
        #expect(admitted.provider == "fixture")
    }

    @Test func r2RuntimePoliciesCannotPassLegacyR1HealthDespiteItsV03Field() throws {
        var body = try #require(JSONSerialization.jsonObject(with: health()) as? [String: Any])
        body["runtimePolicies"] = ResearchAlgorithmRevision.r2.requiredRuntimePolicies
        #expect(body["appLibraryBundleVersion"] as? String == ResearchAlgorithmRevision.r1.bundleVersion)
        let data = try JSONSerialization.data(withJSONObject: body)
        #expect(throws: ResearchTransportError.healthContract) {
            try ResearchServiceHealth.admit(.init(status: 200, contentType: "application/json", body: data))
        }
    }

    @Test(arguments: ["schemaVersion", "pipelineVersion", "appLibraryBundleVersion", "previewPath", "runSidecarPath",
                      "storylineContractSHA256", "observationSemanticContractSHA256", "fieldDegradationContractSHA256",
                      "writerSurfacePolicyVersion", "chapterMediaPolicyVersion", "phoneTestEvidenceProfileVersion",
                      "modelReady", "productionReady", "experimental", "crossRunSemanticCacheUsed",
                      "perceptionBatchMaxFrames", "perceptionBatchMaxAssets", "maxAssets", "provider", "model"])
    func driftedMissingOrWrongTypedHealthIsRejected(_ key: String) throws {
        var body = try JSONSerialization.jsonObject(with: health()) as! [String: Any]
        body[key] = NSNull()
        #expect(throws: (any Error).self) {
            try ResearchServiceHealth.admit(.init(status: 200, contentType: "application/json",
                body: JSONSerialization.data(withJSONObject: body)))
        }
    }

    @Test(arguments: [301, 401, 403, 404, 429, 500, 503])
    func healthHTTPFailureIsNotReadiness(_ status: Int) throws {
        #expect(throws: ResearchTransportError.http(status)) {
            try ResearchServiceHealth.admit(.init(status: status, contentType: "application/json", body: health()))
        }
    }

    @Test func responseTypeAndByteLimitsReject() throws {
        #expect(throws: ResearchTransportError.responseType) {
            try ResearchServiceHealth.admit(.init(status: 200, contentType: "text/html", body: health()))
        }
        #expect(throws: ResearchTransportError.responseSize) {
            try ResearchServiceHealth.admit(.init(status: 200, contentType: "application/json", body: Data(count: 65537)))
        }
    }

    @Test func multipartContainsOnlyManifestAndExactCheckedFrames() async throws {
        let setup = try await package()
        defer { try? FileManager.default.removeItem(at: setup.root) }
        let payload = try await setup.package.checkedPayload(selectedIDs: setup.ids, store: setup.library)
        let body = try ResearchMultipartBody.encode(payload, boundary: "TestBoundary")
        let text = String(decoding: body.data, as: UTF8.self)
        #expect(text.components(separatedBy: "Content-Disposition:").count == 4)
        #expect(text.contains("name=\"manifest\"; filename=\"bundle.json\""))
        #expect(text.hasSuffix("--TestBoundary--\r\n"))
        for part in payload.parts { #expect(body.data.range(of: part.data) != nil) }
        #expect(!text.contains("private-original"))
        #expect(throws: ResearchTransportError.responseSize) { try ResearchMultipartBody.encode(payload, maximumBytes: 1) }
        #expect(throws: (any Error).self) { try ResearchMultipartBody.encode(payload, boundary: "\r\nInjected") }
        #expect(throws: (any Error).self) { try ResearchMultipartBody.encode(payload, boundary: "session") }
    }

    @Test func successSavesAdmittedResearchThenReopensWithoutSecondPOST() async throws {
        let setup = try await package()
        defer { try? FileManager.default.removeItem(at: setup.root) }
        let response = try syntheticResponse(for: setup.package.request)
        let adapter = try X02V041ResearchAdapter()
        _ = try adapter.admit(resultData: response, request: setup.package.request)
        let mock = ResearchMockHTTP(health: try health(), reply: .init(status: 200, contentType: "application/json", body: response))
        let client = try client(root: setup.root, mock: mock)
        let attempt = try await client.submitOnce(package: setup.package, selectedIDs: setup.ids, library: setup.library, configuration: configuration())
        #expect(attempt.semanticState == "EMPTY_DAY") // A legitimate empty response, not a network failure.
        #expect(try await client.results.load(id: attempt.id)?.resultData == response)
        let reopened = try clientForReopen(root: setup.root, mock: mock)
        let record = try await reopened.dispatches.load(manifestSHA256: setup.package.request.manifestSHA256)
        #expect(record?.state == .admitted)
        #expect(record?.attemptID == attempt.id)
        await #expect(throws: ResearchTransportError.alreadySubmitted) {
            try await reopened.submitOnce(package: setup.package, selectedIDs: setup.ids, library: setup.library, configuration: configuration())
        }
        #expect(await mock.posts == 1)
        let requests = await mock.requests
        #expect(requests.map { $0.url!.path } == ["/health", "/x02/v0.4.1/preview"])
        #expect(requests.last?.value(forHTTPHeaderField: "Content-Length") == String(requests.last!.httpBody!.count))
        let journal = try Data(contentsOf: setup.root.appendingPathComponent("X02ResearchDispatchV1/dispatch-" + setup.package.request.manifestSHA256 + ".json"))
        #expect(!String(decoding: journal, as: UTF8.self).contains("test-secret"))
    }

    @Test(arguments: [1, 2, 3])
    func timeoutCancellationAndDisconnectRemainUnconfirmedAcrossRestart(_ mode: Int) async throws {
        let setup = try await package()
        defer { try? FileManager.default.removeItem(at: setup.root) }
        let mock = ResearchMockHTTP(health: try health(), reply: .init(status: 200, contentType: nil, body: Data()), failure: mode)
        let client = try client(root: setup.root, mock: mock)
        await #expect(throws: ResearchTransportError.outcomeUnconfirmed) {
            try await client.submitOnce(package: setup.package, selectedIDs: setup.ids, library: setup.library, configuration: configuration())
        }
        let reopened = try clientForReopen(root: setup.root, mock: mock)
        #expect(try await reopened.dispatches.load(manifestSHA256: setup.package.request.manifestSHA256)?.state == .outcomeUnconfirmed)
        await #expect(throws: ResearchTransportError.alreadySubmitted) {
            try await reopened.submitOnce(package: setup.package, selectedIDs: setup.ids, library: setup.library,
                configuration: ResearchServiceConfiguration(baseURL: URL(string: "https://different.invalid")!, bearerToken: "new-token"))
        }
        #expect(await mock.posts == 1)
    }

    @Test(arguments: [302, 401, 413, 422, 429, 502, 503, 200])
    func returnedErrorOrInvalidResultIsNeverPublishedOrRetried(_ status: Int) async throws {
        let setup = try await package()
        defer { try? FileManager.default.removeItem(at: setup.root) }
        let mock = ResearchMockHTTP(health: try health(), reply: .init(status: status, contentType: "application/json", body: Data("{}".utf8)))
        let client = try client(root: setup.root, mock: mock)
        await #expect(throws: status == 200 ? ResearchTransportError.responseRejected : ResearchTransportError.http(status)) {
            try await client.submitOnce(package: setup.package, selectedIDs: setup.ids, library: setup.library, configuration: configuration())
        }
        #expect(try await client.dispatches.load(manifestSHA256: setup.package.request.manifestSHA256)?.state == .responseRejected)
        #expect(!FileManager.default.fileExists(atPath: setup.root.appendingPathComponent("X02ResearchAttemptsV1").path))
        #expect(await mock.posts == 1)
    }

    @Test func saveFailureDoesNotBecomeSuccessOrOpenRetry() async throws {
        let setup = try await package()
        defer { try? FileManager.default.removeItem(at: setup.root) }
        let mock = ResearchMockHTTP(health: try health(), reply: .init(status: 200, contentType: "application/json", body: try syntheticResponse(for: setup.package.request)))
        let adapter = try X02V041ResearchAdapter()
        let client = ResearchSubmissionClient(transport: .init(perform: { try await mock.perform($0, limit: $1) }),
            dispatches: FileResearchDispatchStore(baseURL: setup.root), results: FileResearchAttemptStore(baseURL: setup.root, adapter: adapter) { _, _ in
                throw ResearchAdmissionError.inaccessible
            }, adapter: adapter)
        await #expect(throws: ResearchTransportError.localPersistenceUnconfirmed) {
            try await client.submitOnce(package: setup.package, selectedIDs: setup.ids, library: setup.library, configuration: configuration())
        }
        #expect(try await client.dispatches.load(manifestSHA256: setup.package.request.manifestSHA256)?.state == .outcomeUnconfirmed)
        #expect(await mock.posts == 1)
    }

    @Test func duplicateConcurrentClientsDispatchAtMostOnce() async throws {
        let setup = try await package()
        defer { try? FileManager.default.removeItem(at: setup.root) }
        let mock = ResearchMockHTTP(health: try health(), reply: .init(status: 200, contentType: "application/json", body: try syntheticResponse(for: setup.package.request)))
        let first = try client(root: setup.root, mock: mock), second = try client(root: setup.root, mock: mock)
        let config = try configuration()
        let successes = await withTaskGroup(of: Bool.self) { group in
            for client in [first, second] {
                group.addTask {
                    do {
                        _ = try await client.submitOnce(package: setup.package, selectedIDs: setup.ids, library: setup.library, configuration: config)
                        return true
                    } catch { return false }
                }
            }
            var count = 0
            for await success in group where success { count += 1 }
            return count
        }
        #expect(successes == 1)
        #expect(await mock.posts == 1)
    }

    @Test func removedSelectionAndPrecancelledTaskNeverDispatch() async throws {
        let setup = try await package()
        defer { try? FileManager.default.removeItem(at: setup.root) }
        let mock = ResearchMockHTTP(health: try health(), reply: .init(status: 200, contentType: nil, body: Data()))
        let client = try client(root: setup.root, mock: mock), config = try configuration()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await client.submitOnce(package: setup.package, selectedIDs: setup.ids, library: setup.library, configuration: config)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        await #expect(throws: (any Error).self) {
            try await client.submitOnce(package: setup.package, selectedIDs: Array(setup.ids.reversed()), library: setup.library, configuration: config)
        }
        #expect(await mock.posts == 0)
        #expect(try await client.dispatches.load(manifestSHA256: setup.package.request.manifestSHA256) == nil)
    }

    @Test func corruptClaimBlocksWithoutSilentlyReplacingIt() async throws {
        let setup = try await package()
        defer { try? FileManager.default.removeItem(at: setup.root) }
        let store = FileResearchDispatchStore(baseURL: setup.root)
        try await store.claim(setup.package.request, endpoint: URL(string: "https://example.invalid/x02/v0.4.1/preview")!)
        let path = setup.root.appendingPathComponent("X02ResearchDispatchV1/dispatch-" + setup.package.request.manifestSHA256 + ".json")
        try Data("corrupt".utf8).write(to: path)
        await #expect(throws: (any Error).self) { try await store.load(manifestSHA256: setup.package.request.manifestSHA256) }
        await #expect(throws: ResearchTransportError.alreadySubmitted) {
            try await store.claim(setup.package.request, endpoint: URL(string: "https://different.invalid")!)
        }
        #expect(try Data(contentsOf: path) == Data("corrupt".utf8))
    }

    @Test(arguments: ["healthContract", "assetLimit", "claimPersistence"])
    func preflightFailuresNeverPOST(_ failure: String) async throws {
        let setup = try await package()
        defer { try? FileManager.default.removeItem(at: setup.root) }
        var body = try JSONSerialization.jsonObject(with: health()) as! [String: Any]
        if failure == "healthContract" { body["modelReady"] = false }
        if failure == "assetLimit" { body["maxAssets"] = 1 }
        if failure == "claimPersistence" {
            try Data("not-a-directory".utf8).write(to: setup.root.appendingPathComponent("X02ResearchDispatchV1"))
        }
        let mock = ResearchMockHTTP(health: try JSONSerialization.data(withJSONObject: body), reply: .init(status: 200, contentType: nil, body: Data()))
        let client = try client(root: setup.root, mock: mock)
        await #expect(throws: (any Error).self) {
            try await client.submitOnce(package: setup.package, selectedIDs: setup.ids, library: setup.library, configuration: configuration())
        }
        #expect(await mock.posts == 0)
    }

    @Test func changedModelBetweenHealthAndResultIsRejected() async throws {
        let setup = try await package()
        defer { try? FileManager.default.removeItem(at: setup.root) }
        var reply = try JSONSerialization.jsonObject(with: syntheticResponse(for: setup.package.request)) as! [String: Any]
        var trace = reply["trace"] as! [String: Any]
        trace["model"] = "different-model"; reply["trace"] = trace
        let mock = ResearchMockHTTP(health: try health(), reply: .init(status: 200, contentType: "application/json", body: try JSONSerialization.data(withJSONObject: reply)))
        let client = try client(root: setup.root, mock: mock)
        await #expect(throws: ResearchTransportError.responseRejected) {
            try await client.submitOnce(package: setup.package, selectedIDs: setup.ids, library: setup.library, configuration: configuration())
        }
        #expect(try await client.dispatches.load(manifestSHA256: setup.package.request.manifestSHA256)?.state == .responseRejected)
    }

    @Test func redirectDelegateDeclinesEvenSameOriginWithoutResumingTask() throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let request = try configuration().request(path: "health", method: "GET")
        let task = session.dataTask(with: request) // Deliberately never resumed; no network.
        let response = try #require(HTTPURLResponse(url: request.url!, statusCode: 307, httpVersion: "HTTP/1.1", headerFields: nil))
        var called = false
        ResearchNoRedirectDelegate().urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: request) { next in
            called = true
            #expect(next == nil)
        }
        #expect(called)
        #expect(task.state == .suspended)
    }

    private func configuration(token: String = "test-secret") throws -> ResearchServiceConfiguration {
        try .init(baseURL: URL(string: "https://example.invalid")!, bearerToken: token)
    }
    private func client(root: URL, mock: ResearchMockHTTP) throws -> ResearchSubmissionClient {
        let adapter = try X02V041ResearchAdapter()
        return .init(transport: .init(perform: { try await mock.perform($0, limit: $1) }),
            dispatches: FileResearchDispatchStore(baseURL: root), results: FileResearchAttemptStore(baseURL: root, adapter: adapter), adapter: adapter)
    }
    private func clientForReopen(root: URL, mock: ResearchMockHTTP) throws -> ResearchSubmissionClient { try client(root: root, mock: mock) }
    private func resource(_ name: String) throws -> Data {
        let bundle = Bundle(for: ResearchSubmissionFixtureBundle.self)
        return try Data(contentsOf: #require(bundle.url(forResource: name, withExtension: "json")))
    }
    private func health() throws -> Data {
        let fixture = try JSONSerialization.jsonObject(with: resource("X02V041_health_NOT_LIVE")) as! [String: Any]
        var body = fixture["body"] as! [String: Any]
        body["model"] = "codex-app-handoff-placeholder-only-r1"
        return try JSONSerialization.data(withJSONObject: body)
    }
    /// Synthetic empty template rebound to generated test identities. No model-result quality claim.
    private func syntheticResponse(for request: ResearchRequestSnapshot) throws -> Data {
        let old = try JSONDecoder().decode(ResearchJSONValue.self, from: resource("X02V041_empty_bundle"))
        let new = try JSONDecoder().decode(ResearchJSONValue.self, from: request.manifestData)
        var result = String(decoding: try resource("X02V041_empty_result"), as: UTF8.self)
        for (before, after) in zip(try old.list("assets"), try new.list("assets")) {
            let oldID = try before.text("asset_id").replacingOccurrences(of: "asset_", with: "")
            let newID = try after.text("asset_id").replacingOccurrences(of: "asset_", with: "")
            result = result.replacingOccurrences(of: oldID, with: newID)
        }
        var object = try JSONSerialization.jsonObject(with: Data(result.utf8)) as! [String: Any]
        object["session_id"] = request.sessionID
        object["bundle_manifest_sha256"] = request.manifestSHA256
        return try JSONSerialization.data(withJSONObject: object)
    }
    private func package() async throws -> (root: URL, library: FileRawAssetStore, package: ResearchEvidencePackage, ids: [UUID]) {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("ResearchSubmission-" + UUID().uuidString)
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
        return (root, store, try await ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: ids), ids)
    }
    @MainActor private func jpeg(_ index: Int) throws -> Data {
        let image = UIGraphicsImageRenderer(size: .init(width: 20, height: 20)).image { context in
            (index == 0 ? UIColor.red : UIColor.blue).setFill()
            context.fill(.init(x: 0, y: 0, width: 20, height: 20))
        }
        return try #require(image.jpegData(compressionQuality: 0.8))
    }
}
