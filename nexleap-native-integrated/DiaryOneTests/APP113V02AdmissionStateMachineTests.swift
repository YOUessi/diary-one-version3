import Foundation
import Testing
import UIKit
@testable import DiaryOneInternal

private enum APP113FixtureError: Error {
    case invalidRequest
}

private struct APP113PostReply: Sendable {
    let status: Int
    let replayed: Bool
    let revision: Int
    let state: String
    let externalEffectState: String
    let cancelRequested: Bool
    let cancelEffect: String
    let errorCode: String?

    static let initial = Self(status: 202, replayed: false, revision: 1, state: "QUEUED",
        externalEffectState: "NOT_STARTED", cancelRequested: false, cancelEffect: "NONE", errorCode: nil)
}

private enum APP113SubmissionMode: Sendable {
    case initial202
    case lost202
    case rejected422
    case foreign202
    case malformed202
    case custom(APP113PostReply)
}

/// XCTest-only in-process service. It never creates URLSession, a listener, a
/// worker, a provider client, or a model request, and it accepts only the
/// separately frozen APP113 `.invalid` identity.
private actor APP113InjectedService {
    static let deploymentID = "app113-injected-deployment-001"
    let authorization: JobServiceAuthorization
    let mode: APP113SubmissionMode
    let jobID = UUID(uuidString: "11311311-3113-4113-8113-113113113113")!
    private(set) var requests: [URLRequest] = []
    private(set) var submittedContext: JobServiceContext?

    init(authorization: JobServiceAuthorization, mode: APP113SubmissionMode) {
        self.authorization = authorization
        self.mode = mode
    }

    func perform(_ request: URLRequest, limit: Int) throws -> ResearchHTTPResponse {
        requests.append(request)
        guard request.url?.scheme == "https", request.url?.host == "app113-injected.invalid",
              limit == 64 * 1_024, let path = request.url?.path else {
            throw APP113FixtureError.invalidRequest
        }
        if path == "/v1/service-info", request.httpMethod == "GET", request.httpBody == nil {
            return try response([
                "contract_id": authorization.contractID,
                "principal_id": authorization.principalID,
                "service_scope_id": authorization.serviceScopeID,
                "deployment_id": Self.deploymentID,
                "algorithm_source_sha256": authorization.algorithmSourceSHA256,
                "accepted_profile_ids": [authorization.processingProfileID],
                "accepting_jobs": true,
                "limits": [
                    "max_request_bytes": 1_000_000,
                    "max_request_context_bytes": 65_536,
                    "max_manifest_bytes": 100_000,
                    "max_input_bytes": 900_000,
                    "max_result_bytes": 1_000_000,
                    "max_assets": 2,
                    "max_frames": 2,
                    "max_queued_jobs": 1,
                    "max_active_attempts": 1
                ]
            ])
        }
        if path == "/v1/jobs", request.httpMethod == "POST" {
            submittedContext = try decodeContext(request)
            switch mode {
            case .initial202:
                return try jobResponse(.initial)
            case .lost202:
                throw URLError(.networkConnectionLost)
            case .rejected422:
                let context = try boundContext()
                return try response([
                    "contract_id": context.contractID,
                    "code": "EVIDENCE_INVALID",
                    "client_action": "QUERY_ATTEMPT",
                    "client_attempt_id": context.clientAttemptID.uuidString.lowercased(),
                    "job_id": NSNull()
                ], status: 422)
            case .foreign202:
                var object = try dictionary(job(.initial))
                object["principal_id"] = "app113-foreign-principal"
                object["replayed"] = false
                return try response(object, status: 202)
            case .malformed202:
                var object = try dictionary(job(.initial))
                object.removeValue(forKey: "error_code")
                object["replayed"] = false
                return try response(object, status: 202)
            case .custom(let reply):
                return try jobResponse(reply)
            }
        }
        let context = try boundContext()
        if path == "/v1/attempts/\(context.clientAttemptID.uuidString.lowercased())",
           request.httpMethod == "GET", request.httpBody == nil {
            let rejected: Bool
            if case .rejected422 = mode { rejected = true } else { rejected = false }
            let attempt = JobServiceAttempt(contractID: context.contractID, principalID: context.principalID,
                serviceScopeID: context.serviceScopeID, clientAttemptID: context.clientAttemptID,
                revision: rejected ? 1 : 2, admissionState: rejected ? "REJECTED" : "ACCEPTED",
                jobID: rejected ? nil : jobID, cancelRequested: false, cancelEffect: "NONE",
                errorCode: rejected ? "EVIDENCE_INVALID" : nil)
            return try encoded(attempt)
        }
        if path == "/v1/jobs/\(jobID.uuidString.lowercased())",
           request.httpMethod == "GET", request.httpBody == nil {
            return try encoded(job(.initial))
        }
        throw APP113FixtureError.invalidRequest
    }

    private func decodeContext(_ request: URLRequest) throws -> JobServiceContext {
        guard let body = request.httpBody,
              request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true,
              request.value(forHTTPHeaderField: "Content-Length") == String(body.count),
              let headerEnd = body.range(of: Data("\r\n\r\n".utf8))?.upperBound,
              let ending = body.range(of: Data("\r\n--".utf8), in: headerEnd..<body.endIndex)?.lowerBound else {
            throw APP113FixtureError.invalidRequest
        }
        let prefix = String(decoding: body[..<headerEnd], as: UTF8.self)
        guard prefix.contains("name=\"request_context\"") else { throw APP113FixtureError.invalidRequest }
        let context = try JSONDecoder().decode(JobServiceContext.self, from: body[headerEnd..<ending])
        try context.validate(authorization: authorization)
        return context
    }

    private func boundContext() throws -> JobServiceContext {
        guard let submittedContext else { throw APP113FixtureError.invalidRequest }
        return submittedContext
    }

    private func job(_ reply: APP113PostReply) throws -> JobServiceJob {
        let context = try boundContext()
        return .init(contractID: context.contractID, principalID: context.principalID,
            serviceScopeID: context.serviceScopeID, jobID: jobID,
            clientAttemptID: context.clientAttemptID, revision: reply.revision, state: reply.state,
            inputManifestSHA256: context.manifestSHA256,
            algorithmSourceSHA256: context.algorithmSourceSHA256,
            processingProfileID: context.processingProfileID,
            externalEffectState: reply.externalEffectState,
            cancelRequested: reply.cancelRequested, cancelEffect: reply.cancelEffect,
            result: nil, errorCode: reply.errorCode)
    }

    private func jobResponse(_ reply: APP113PostReply) throws -> ResearchHTTPResponse {
        var object = try dictionary(job(reply))
        object["replayed"] = reply.replayed
        return try response(object, status: reply.status)
    }

    private func dictionary<T: Encodable>(_ value: T) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any] else {
            throw APP113FixtureError.invalidRequest
        }
        return object
    }

    private func encoded<T: Encodable>(_ value: T) throws -> ResearchHTTPResponse {
        try response(dictionary(value))
    }

    private func response(_ object: [String: Any], status: Int = 200) throws -> ResearchHTTPResponse {
        .init(status: status, contentType: "application/json",
              body: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
    }
}

/// APP113 proves only App behavior around injected responses. No response in
/// this suite is evidence of Backend admission or algorithm execution.
struct APP113V02AdmissionStateMachineTests {
    private struct Fixture {
        let root: URL
        let library: FileRawAssetStore
        let package: ResearchEvidencePackage
        let ids: [UUID]
        let authorization: JobServiceAuthorization
        let service: APP113InjectedService
    }

    @Test func exactInitial202PersistsSchema2AndReopensGETOnly() async throws {
        let fixture = try await makeFixture(mode: .initial202)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let first = try coordinator(fixture)
        let submitted = try await first.submitOnce(package: fixture.package,
            selectedIDs: fixture.ids, library: fixture.library)
        let wireContext = await fixture.service.submittedContext
        #expect(submitted.schemaVersion == 2)
        #expect(submitted.context == wireContext)
        #expect(submitted.latestJob?.revision == 1)
        #expect(submitted.latestJob?.state == "QUEUED")
        #expect(submitted.latestJob?.externalEffectState == "NOT_STARTED")
        #expect(submitted.latestJob?.result == nil)
        #expect(submitted.latestJob?.cancelRequested == false)
        #expect(submitted.latestJob?.cancelEffect == "NONE")
        #expect(submitted.latestJob?.errorCode == nil)
        #expect(submitted.latestJob?.clientAttemptID == submitted.context.clientAttemptID)
        #expect(submitted.latestJob?.principalID == submitted.context.principalID)
        #expect(submitted.latestJob?.serviceScopeID == submitted.context.serviceScopeID)
        #expect(submitted.latestJob?.inputManifestSHA256 == submitted.context.manifestSHA256)
        #expect(submitted.latestJob?.algorithmSourceSHA256 == submitted.context.algorithmSourceSHA256)
        #expect(submitted.latestJob?.processingProfileID == submitted.context.processingProfileID)
        let receipt = try await first.evidenceReceipts.load(manifestSHA256: submitted.context.manifestSHA256)
        let dispatch = try await first.legacyDispatches.load(manifestSHA256: submitted.context.manifestSHA256)
        #expect(receipt != nil)
        #expect(dispatch != nil)

        let journalURL = fixture.root.appendingPathComponent("CloudJobAttemptsV1/job-"
            + submitted.context.manifestSHA256 + ".json")
        let journalObject = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: journalURL)) as? [String: Any])
        #expect(journalObject["schemaVersion"] as? Int == 2)
        let journalHashes = try await first.journal.listManifestSHA256s()
        #expect(journalHashes == [submitted.context.manifestSHA256])

        let reopened = try coordinator(fixture)
        let recovered = try await reopened.recoverPersisted(manifestSHA256: submitted.context.manifestSHA256)
        #expect(recovered.context == submitted.context)
        #expect(recovered.latestAttempt?.admissionState == "ACCEPTED")
        #expect(recovered.latestAttempt?.jobID == submitted.latestJob?.jobID)
        #expect(recovered.latestJob == submitted.latestJob)
        let requests = await fixture.service.requests
        let jobID = fixture.service.jobID
        #expect(requests.map { $0.url?.path } == ["/v1/service-info", "/v1/jobs",
            "/v1/attempts/\(submitted.context.clientAttemptID.uuidString.lowercased())",
            "/v1/jobs/\(jobID.uuidString.lowercased())"])
        #expect(requests.filter { $0.httpMethod == "POST" && $0.url?.path == "/v1/jobs" }.count == 1)
        #expect(requests.dropFirst(2).allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
        #expect(requests.allSatisfy { $0.url?.host == "app113-injected.invalid" })
    }

    @Test func lost202KeepsOriginalClaimAndRecoversByGETOnly() async throws {
        let fixture = try await makeFixture(mode: .lost202)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let first = try coordinator(fixture)
        await #expect(throws: ResearchTransportError.outcomeUnconfirmed) {
            try await first.submitOnce(package: fixture.package, selectedIDs: fixture.ids, library: fixture.library)
        }
        let hash = fixture.package.request.manifestSHA256
        let claimed = try #require(try await first.journal.load(manifestSHA256: hash))
        let wireContext = await fixture.service.submittedContext
        #expect(claimed.schemaVersion == 2)
        #expect(claimed.context == wireContext)
        #expect(claimed.latestJob == nil)
        let receipt = try await first.evidenceReceipts.load(manifestSHA256: hash)
        let dispatch = try await first.legacyDispatches.load(manifestSHA256: hash)
        #expect(receipt != nil)
        #expect(dispatch != nil)

        let recovered = try await coordinator(fixture).recoverPersisted(manifestSHA256: hash)
        #expect(recovered.context.clientAttemptID == claimed.context.clientAttemptID)
        #expect(recovered.latestAttempt?.jobID == recovered.latestJob?.jobID)
        #expect(recovered.latestJob?.state == "QUEUED")
        let requests = await fixture.service.requests
        #expect(requests.filter { $0.httpMethod == "POST" && $0.url?.path == "/v1/jobs" }.count == 1)
        #expect(requests.dropFirst(2).allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
    }

    @Test func evidence422ConvergesToRejectedWithoutSecondPost() async throws {
        let fixture = try await makeFixture(mode: .rejected422)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let first = try coordinator(fixture)
        await #expect(throws: ResearchTransportError.outcomeUnconfirmed) {
            try await first.submitOnce(package: fixture.package, selectedIDs: fixture.ids, library: fixture.library)
        }
        let hash = fixture.package.request.manifestSHA256
        let claimed = try #require(try await first.journal.load(manifestSHA256: hash))
        #expect(claimed.latestAttempt == nil && claimed.latestJob == nil)
        let recovered = try await coordinator(fixture).recoverPersisted(manifestSHA256: hash)
        #expect(recovered.context == claimed.context)
        #expect(recovered.latestAttempt?.admissionState == "REJECTED")
        #expect(recovered.latestAttempt?.errorCode == "EVIDENCE_INVALID")
        #expect(recovered.latestAttempt?.jobID == nil && recovered.latestJob == nil)
        let receipt = try await first.evidenceReceipts.load(manifestSHA256: hash)
        let dispatch = try await first.legacyDispatches.load(manifestSHA256: hash)
        #expect(receipt != nil)
        #expect(dispatch != nil)
        let before = await fixture.service.requests.count
        await #expect(throws: ResearchTransportError.alreadySubmitted) {
            try await first.submitOnce(package: fixture.package, selectedIDs: fixture.ids, library: fixture.library)
        }
        let afterRetry = await fixture.service.requests
        #expect(afterRetry.count == before)
        #expect(afterRetry.filter { $0.httpMethod == "POST" && $0.url?.path == "/v1/jobs" }.count == 1)
        // Hoist the optional-chain filter out of #expect's property macro;
        // newer Testing macros otherwise emit invalid optional Array access.
        let detailRequestsAfterRetry = afterRetry.filter { $0.url?.path.hasPrefix("/v1/jobs/") == true }
        #expect(detailRequestsAfterRetry.isEmpty)
    }

    @Test func foreignOrMalformed202KeepsGuardsAndNeverRetries() async throws {
        for mode in [APP113SubmissionMode.foreign202, .malformed202] {
            let fixture = try await makeFixture(mode: mode)
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let coordinator = try coordinator(fixture)
            await #expect(throws: ResearchTransportError.outcomeUnconfirmed) {
                try await coordinator.submitOnce(package: fixture.package,
                    selectedIDs: fixture.ids, library: fixture.library)
            }
            let hash = fixture.package.request.manifestSHA256
            let record = try #require(try await coordinator.journal.load(manifestSHA256: hash))
            let submittedContext = await fixture.service.submittedContext
            #expect(record.schemaVersion == 2)
            #expect(record.context == submittedContext)
            #expect(record.latestAttempt == nil && record.latestJob == nil)
            let receipt = try await coordinator.evidenceReceipts.load(manifestSHA256: hash)
            let dispatch = try await coordinator.legacyDispatches.load(manifestSHA256: hash)
            #expect(receipt != nil)
            #expect(dispatch != nil)
            let before = await fixture.service.requests.count
            await #expect(throws: ResearchTransportError.alreadySubmitted) {
                try await coordinator.submitOnce(package: fixture.package,
                    selectedIDs: fixture.ids, library: fixture.library)
            }
            let afterRetry = await fixture.service.requests
            #expect(afterRetry.count == before)
            #expect(afterRetry.filter {
                $0.httpMethod == "POST" && $0.url?.path == "/v1/jobs"
            }.count == 1)
        }
    }

    @Test func postStatusReplayAndInitialStateMatrixIsFailClosed() async throws {
        let fixture = try await makeFixture(mode: .initial202)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let payload = try await fixture.package.checkedPayload(selectedIDs: fixture.ids, store: fixture.library)
        let context = try JobServiceContext.make(authorization: fixture.authorization,
            clientAttemptID: UUID(uuidString: "11300000-0000-4000-8000-000000000113")!, payload: payload)

        let replay = APP113PostReply(status: 200, replayed: true, revision: 2, state: "RUNNING",
            externalEffectState: "POSSIBLY_INCURRED", cancelRequested: false, cancelEffect: "NONE", errorCode: nil)
        let replayService = APP113InjectedService(authorization: fixture.authorization, mode: .custom(replay))
        let replayClient = try client(authorization: fixture.authorization, service: replayService)
        let replayPermit = try await replayClient.preflight()
        let replayedJob = try await replayClient.submit(checkedPayload: payload, context: context, preflight: replayPermit)
        #expect(replayedJob.revision == 2 && replayedJob.state == "RUNNING")
        let replayRequests = await replayService.requests
        #expect(replayRequests.count == 2)
        #expect(replayRequests.filter { $0.httpMethod == "POST" && $0.url?.path == "/v1/jobs" }.count == 1)

        let invalidReplies = [
            APP113PostReply(status: 202, replayed: false, revision: 1, state: "RUNNING",
                externalEffectState: "POSSIBLY_INCURRED", cancelRequested: false, cancelEffect: "NONE", errorCode: nil),
            APP113PostReply(status: 202, replayed: false, revision: 2, state: "QUEUED",
                externalEffectState: "NOT_STARTED", cancelRequested: false, cancelEffect: "NONE", errorCode: nil),
            APP113PostReply(status: 202, replayed: false, revision: 1, state: "QUEUED",
                externalEffectState: "NOT_STARTED", cancelRequested: true, cancelEffect: "NOT_CONFIRMED", errorCode: nil),
            APP113PostReply(status: 202, replayed: false, revision: 1, state: "QUEUED",
                externalEffectState: "NOT_STARTED", cancelRequested: false, cancelEffect: "NONE", errorCode: "FIXTURE_ERROR"),
            APP113PostReply(status: 202, replayed: true, revision: 1, state: "QUEUED",
                externalEffectState: "NOT_STARTED", cancelRequested: false, cancelEffect: "NONE", errorCode: nil),
            APP113PostReply(status: 200, replayed: false, revision: 2, state: "RUNNING",
                externalEffectState: "POSSIBLY_INCURRED", cancelRequested: false, cancelEffect: "NONE", errorCode: nil)
        ]
        for reply in invalidReplies {
            let service = APP113InjectedService(authorization: fixture.authorization, mode: .custom(reply))
            let subject = try client(authorization: fixture.authorization, service: service)
            let permit = try await subject.preflight()
            await #expect(throws: JobServiceError.invalidWire) {
                try await subject.submit(checkedPayload: payload, context: context, preflight: permit)
            }
            let requests = await service.requests
            #expect(requests.count == 2)
            #expect(requests.allSatisfy { $0.url?.host == "app113-injected.invalid" })
        }
    }

    private func makeFixture(mode: APP113SubmissionMode) async throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("APP113-" + UUID().uuidString)
        let library = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        var ids: [UUID] = []
        for index in 0..<2 {
            let workspace = try await library.beginImport()
            let bytes = try await jpeg(index)
            let name = "app113-generated-\(index).jpg"
            try bytes.write(to: workspace.directory.appendingPathComponent(name))
            let id = UUID(), date = Date(timeIntervalSince1970: 1_700_000_000 + Double(index))
            let raw = PreparedRawAsset(id: id, source: .photoLibraryTest, kind: .photo,
                importedAt: date, capturedAt: date, captureTimeTrust: .photoLibraryAsset,
                captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
                sourceAssetIdentifier: nil, location: nil, localDay: LocalDay(date: date, timeZone: .gmt),
                durationSeconds: nil, pixelWidth: 20, pixelHeight: 20, fileSizeBytes: Int64(bytes.count),
                contentSHA256: PinnedResearchSchema.digest(bytes), selectionOrder: index, stagedFilename: name)
            let receipt = try await library.commitImport([raw], from: workspace)
            ids.append(try #require(receipt.importedAssets.first).id)
        }
        let package = try await ResearchEvidencePackageBuilder(baseURL: root, store: library, revision: .r2)
            .build(selectedIDs: ids)
        let authorization = try JobServiceAuthorization(
            authorizedOrigin: URL(string: "https://app113-injected.invalid")!,
            contractID: JobServiceValidation.contractV02,
            principalID: "app113-injected-principal-001",
            serviceScopeID: "app113-injected-scope-001",
            algorithmSourceSHA256: ResearchAlgorithmRevision.r2.sourceSHA256,
            processingProfileID: "app113_v02_r2_injected_state_fixture_v1",
            resultSchemaSHA256: ResearchAlgorithmRevision.r2.outputSHA256,
            profileMaxResultBytes: 1_000_000)
        #expect(authorization.authorizedOrigin.absoluteString == "https://app113-injected.invalid")
        #expect(authorization.processingProfileID == "app113_v02_r2_injected_state_fixture_v1")
        #expect(authorization.principalID == "app113-injected-principal-001")
        #expect(authorization.serviceScopeID == "app113-injected-scope-001")
        #expect(APP113InjectedService.deploymentID == "app113-injected-deployment-001")
        let service = APP113InjectedService(authorization: authorization, mode: mode)
        return .init(root: root, library: library, package: package, ids: ids,
                     authorization: authorization, service: service)
    }

    private func coordinator(_ fixture: Fixture) throws -> JobRecoveryCoordinator {
        let adapter = try X02V041ResearchAdapter(revision: .r2)
        return .init(client: try client(authorization: fixture.authorization, service: fixture.service),
            journal: .init(baseURL: fixture.root), legacyDispatches: .init(baseURL: fixture.root),
            results: .init(baseURL: fixture.root, adapter: adapter), adapter: adapter,
            expectedProvider: "app113-injected-provider", expectedModel: "app113-injected-model")
    }

    private func client(authorization: JobServiceAuthorization,
                        service: APP113InjectedService) throws -> JobServiceClient {
        .init(config: try .init(baseURL: authorization.authorizedOrigin,
                               bearerToken: "app113-synthetic-not-a-real-secret"),
              authorization: authorization,
              transport: .init(perform: { try await service.perform($0, limit: $1) }))
    }

    @MainActor private func jpeg(_ index: Int) throws -> Data {
        let image = UIGraphicsImageRenderer(size: .init(width: 20, height: 20)).image { context in
            (index == 0 ? UIColor.magenta : UIColor.cyan).setFill()
            context.fill(.init(x: 0, y: 0, width: 20, height: 20))
        }
        return try #require(image.jpegData(compressionQuality: 0.8))
    }
}
