import Foundation
import Testing
import UIKit
@testable import DiaryOneInternal

private enum InternalCloudPipelineFixtureError: Error {
    case invalidRequest
    case missingContext
}

/// In-process test double only: no listener, URLSession, credential, model or
/// external effect. It deliberately returns only a permanently queued Job.
private actor InternalCloudPipelineFixtureService {
    let authorization: JobServiceAuthorization
    let serviceInfo: Data?
    let jobID = UUID(uuidString: "11611611-6116-4116-8116-116116116116")!
    private var context: JobServiceContext?
    private(set) var requests: [URLRequest] = []

    init(authorization: JobServiceAuthorization, serviceInfo: Data? = nil) {
        self.authorization = authorization
        self.serviceInfo = serviceInfo
    }

    func bind(context: JobServiceContext) {
        self.context = context
    }

    func requestMethods() -> [String] {
        requests.map { ($0.httpMethod ?? "") + " " + ($0.url?.path ?? "") }
    }

    func perform(_ request: URLRequest, limit: Int) throws -> ResearchHTTPResponse {
        requests.append(request)
        guard request.url?.scheme == "https", request.url?.host == "app116-pipeline.invalid",
              limit == 64 * 1_024, let path = request.url?.path else {
            throw InternalCloudPipelineFixtureError.invalidRequest
        }
        if path == "/v1/service-info", request.httpMethod == "GET", request.httpBody == nil {
            if let serviceInfo {
                return ResearchHTTPResponse(status: 200, contentType: "application/json", body: serviceInfo)
            }
            return try json([
                "contract_id": authorization.contractID,
                "principal_id": authorization.principalID,
                "service_scope_id": authorization.serviceScopeID,
                "deployment_id": "app116-pipeline-fixture-001",
                "algorithm_source_sha256": authorization.algorithmSourceSHA256,
                "accepted_profile_ids": [authorization.processingProfileID],
                "accepting_jobs": true,
                "limits": [
                    "max_request_bytes": 66 * 1_024 * 1_024,
                    "max_request_context_bytes": 64 * 1_024,
                    "max_manifest_bytes": 2 * 1_024 * 1_024,
                    "max_input_bytes": 64 * 1_024 * 1_024,
                    "max_result_bytes": authorization.profileMaxResultBytes!,
                    "max_assets": 200,
                    "max_frames": 1_200,
                    "max_queued_jobs": 1,
                    "max_active_attempts": 1
                ]
            ])
        }
        guard let context else { throw InternalCloudPipelineFixtureError.missingContext }
        if path == "/v1/jobs", request.httpMethod == "POST",
           request.value(forHTTPHeaderField: "X-Diary-Expected-Principal") == context.principalID,
           request.value(forHTTPHeaderField: "X-Diary-Expected-Scope") == context.serviceScopeID,
           request.httpBody != nil {
            var object = try dictionary(job(context: context))
            object["replayed"] = false
            return try json(object, status: 202)
        }
        if path == "/v1/attempts/\(context.clientAttemptID.uuidString.lowercased())",
           request.httpMethod == "GET", request.httpBody == nil {
            return try encoded(JobServiceAttempt(
                contractID: context.contractID,
                principalID: context.principalID,
                serviceScopeID: context.serviceScopeID,
                clientAttemptID: context.clientAttemptID,
                revision: 2,
                admissionState: "ACCEPTED",
                jobID: jobID,
                cancelRequested: false,
                cancelEffect: "NONE",
                errorCode: nil
            ))
        }
        if path == "/v1/jobs/\(jobID.uuidString.lowercased())",
           request.httpMethod == "GET", request.httpBody == nil {
            return try encoded(job(context: context))
        }
        throw InternalCloudPipelineFixtureError.invalidRequest
    }

    private func job(context: JobServiceContext) -> JobServiceJob {
        JobServiceJob(
            contractID: context.contractID,
            principalID: context.principalID,
            serviceScopeID: context.serviceScopeID,
            jobID: jobID,
            clientAttemptID: context.clientAttemptID,
            revision: 1,
            state: "QUEUED",
            inputManifestSHA256: context.manifestSHA256,
            algorithmSourceSHA256: context.algorithmSourceSHA256,
            processingProfileID: context.processingProfileID,
            externalEffectState: "NOT_STARTED",
            cancelRequested: false,
            cancelEffect: "NONE",
            result: nil,
            errorCode: nil
        )
    }

    private func encoded<T: Encodable>(_ value: T) throws -> ResearchHTTPResponse {
        ResearchHTTPResponse(status: 200, contentType: "application/json", body: try JSONEncoder().encode(value))
    }

    private func dictionary<T: Encodable>(_ value: T) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any] else {
            throw InternalCloudPipelineFixtureError.invalidRequest
        }
        return object
    }

    private func json(_ object: [String: Any], status: Int = 200) throws -> ResearchHTTPResponse {
        ResearchHTTPResponse(
            status: status,
            contentType: "application/json; charset=utf-8",
            body: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        )
    }
}

@Suite("Internal cloud Job composition")
struct InternalCloudJobPipelineTests {
    @MainActor
    @Test("local preparation sends nothing and one confirmed draft can POST only once")
    func localPrepareAndSingleSubmit() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("InternalCloudJobPipeline-\(UUID().uuidString)", isDirectory: true)
        let rawStore = FileRawAssetStore(rootURL: root.appendingPathComponent("RawAssets", isDirectory: true))
        let diary = FileDiaryArchive(rootURL: root.appendingPathComponent("DiaryArchive", isDirectory: true))
        let day = LocalDay(rawValue: "2026-09-05")
        let rawID = try await importPhoto(day: day, into: rawStore)
        let identity = InternalCloudJobIdentity.r2V163Staging
        let endpoint = try #require(URL(string: "https://app116-pipeline.invalid"))
        let profile = try InternalCloudConnectionProfile(
            endpoint: endpoint,
            bearerToken: "synthetic-not-a-real-secret",
            certificateSHA256: String(repeating: "0", count: 64)
        )
        let authorization = try identity.authorization(origin: endpoint)
        let service = InternalCloudPipelineFixtureService(
            authorization: authorization, serviceInfo: try Cloud005Fixture.data("service_info")
        )
        let attemptID = UUID(uuidString: "11600000-0000-4000-8000-000000000116")!
        let pipeline = try InternalCloudJobPipeline(
            baseURL: root,
            rawAssetStore: rawStore,
            diaryArchive: diary,
            profile: profile,
            identity: identity,
            transport: ResearchHTTPTransport { request, limit in
                try await service.perform(request, limit: limit)
            },
            now: { Date(timeIntervalSince1970: 1_788_585_600) },
            makeClientAttemptID: { attemptID }
        )

        try await pipeline.checkService()
        #expect(await service.requestMethods() == ["GET /v1/service-info"])

        let draft = try await pipeline.prepare(day: day)
        #expect(draft.summary.day == day)
        #expect(draft.summary.photoCount == 1)
        #expect(draft.summary.videoCount == 0)
        #expect(draft.summary.importedItemCount == 1)
        #expect(draft.summary.evidenceBytes > 0)
        #expect(draft.selectedIDs == [rawID])
        #expect(await service.requestMethods() == ["GET /v1/service-info"])

        let payload = try await draft.package.checkedPayload(selectedIDs: draft.selectedIDs, store: rawStore)
        let context = try JobServiceContext.make(
            authorization: authorization,
            clientAttemptID: attemptID,
            payload: payload
        )
        await service.bind(context: context)

        let submitted = try await pipeline.submitOnce(draft)
        let fixtureJobID = service.jobID
        #expect(submitted.stage == .queued)
        #expect(submitted.jobID == fixtureJobID)
        #expect(await service.requestMethods() == [
            "GET /v1/service-info", "GET /v1/service-info", "POST /v1/jobs"
        ])

        await #expect(throws: ResearchTransportError.alreadySubmitted) {
            try await pipeline.submitOnce(draft)
        }
        #expect(await service.requestMethods().filter { $0 == "POST /v1/jobs" }.count == 1)

        let hashes = try await pipeline.manifestSHA256sRequiringRecovery()
        #expect(hashes == [draft.package.request.manifestSHA256])
        let recovered = try await pipeline.reconcile(manifestSHA256: hashes[0])
        #expect(recovered.stage == .queued)
        #expect(await service.requestMethods().filter { $0 == "POST /v1/jobs" }.count == 1)
        #expect(await service.requestMethods().suffix(2) == [
            "GET /v1/attempts/\(attemptID.uuidString.lowercased())",
            "GET /v1/jobs/\(fixtureJobID.uuidString.lowercased())"
        ])
    }

    @MainActor
    @Test("preparing then cancelling in the UI controller emits zero requests")
    func controllerCancelIsZeroNetwork() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("InternalCloudJobController-\(UUID().uuidString)", isDirectory: true)
        let rawStore = FileRawAssetStore(rootURL: root.appendingPathComponent("RawAssets", isDirectory: true))
        let diary = FileDiaryArchive(rootURL: root.appendingPathComponent("DiaryArchive", isDirectory: true))
        let day = LocalDay(rawValue: "2026-09-05")
        _ = try await importPhoto(day: day, into: rawStore)
        let identity = InternalCloudJobIdentity(
            contractID: JobServiceValidation.contractV02,
            principalID: "app116-controller-principal-001",
            serviceScopeID: "app116-controller-scope-001",
            processingProfileID: "app116_controller_r2_v163_fixture_v1",
            algorithmSourceSHA256: ResearchAlgorithmRevision.r2.sourceSHA256,
            resultSchemaSHA256: ResearchAlgorithmRevision.r2.outputSHA256,
            profileMaxResultBytes: 1_048_576,
            expectedProvider: "fixture",
            expectedModel: "app116-controller-no-model"
        )
        let endpoint = try #require(URL(string: "https://app116-pipeline.invalid"))
        let authorization = try identity.authorization(origin: endpoint)
        let service = InternalCloudPipelineFixtureService(authorization: authorization)
        let pipeline = try InternalCloudJobPipeline(
            baseURL: root,
            rawAssetStore: rawStore,
            diaryArchive: diary,
            profile: InternalCloudConnectionProfile(
                endpoint: endpoint,
                bearerToken: "synthetic-not-a-real-secret",
                certificateSHA256: String(repeating: "0", count: 64)
            ),
            identity: identity,
            transport: ResearchHTTPTransport { request, limit in
                try await service.perform(request, limit: limit)
            }
        )
        let profileStore = InternalCloudConnectionStore(
            service: "com.nexleap.diaryone.tests.cloud-controller.\(UUID().uuidString)"
        )
        let controller = InternalCloudJobController(
            storageNamespace: "UnusedTestNamespace",
            profileStore: profileStore,
            pipelineFactory: { _ in pipeline }
        )
        await controller.start()
        controller.endpointText = endpoint.absoluteString
        controller.bearerTokenDraft = "synthetic-not-a-real-secret"
        controller.certificatePinText = String(repeating: "0", count: 64)
        await controller.saveProfile()
        #expect(controller.hasSavedProfile)

        await controller.prepareUpload(for: day)
        #expect(controller.isUploadConfirmationPresented)
        #expect(controller.uploadSummary?.importedItemCount == 1)
        #expect(await service.requestMethods().isEmpty)

        controller.cancelPreparedUpload()
        #expect(!controller.isUploadConfirmationPresented)
        #expect(controller.uploadSummary == nil)
        #expect(controller.processingDay == nil)
        #expect(controller.statusMessage.contains("No network request"))
        #expect(await service.requestMethods().isEmpty)
        try await profileStore.delete()
    }

    @MainActor
    @Test("Cloud005 original three-asset boundary is enforced before any POST", arguments: [3, 4])
    func originalCloudAssetLimit(_ count: Int) async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Cloud005AssetLimit-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("raw"))
        let day = LocalDay(rawValue: "2026-09-05")
        for index in 0..<count { _ = try await importPhoto(day: day, into: store, hue: CGFloat(index) / 5) }
        let origin = URL(string: "https://app116-pipeline.invalid")!
        let auth = try InternalCloudJobIdentity.r2V163Staging.authorization(origin: origin)
        let service = InternalCloudPipelineFixtureService(authorization: auth, serviceInfo: try Cloud005Fixture.data("service_info"))
        let attemptID = UUID()
        let pipeline = try InternalCloudJobPipeline(
            baseURL: root, rawAssetStore: store,
            diaryArchive: FileDiaryArchive(rootURL: root.appendingPathComponent("diary")),
            profile: .init(endpoint: origin, bearerToken: "synthetic-only", certificateSHA256: String(repeating: "0", count: 64)),
            identity: .r2V163Staging,
            transport: .init { try await service.perform($0, limit: $1) },
            makeClientAttemptID: { attemptID }
        )
        let draft = try await pipeline.prepare(day: day)
        #expect(draft.summary.importedItemCount == count)
        #expect(await service.requestMethods().isEmpty)
        let payload = try await draft.package.checkedPayload(selectedIDs: draft.selectedIDs, store: store)
        await service.bind(context: try JobServiceContext.make(authorization: auth, clientAttemptID: attemptID, payload: payload))
        if count == 3 {
            #expect(try await pipeline.submitOnce(draft).stage == .queued)
            #expect(await service.requestMethods() == ["GET /v1/service-info", "POST /v1/jobs"])
        } else {
            // Existing coordinator deliberately retains its durable claim even
            // for local post-claim validation errors. It must not retry or POST.
            await #expect(throws: ResearchTransportError.outcomeUnconfirmed) { try await pipeline.submitOnce(draft) }
            await #expect(throws: ResearchTransportError.alreadySubmitted) { try await pipeline.submitOnce(draft) }
            #expect(await service.requestMethods() == ["GET /v1/service-info"])
        }
    }

    @MainActor
    private func importPhoto(day: LocalDay, into store: FileRawAssetStore, hue: CGFloat = 0.7) async throws -> UUID {
        let image = UIGraphicsImageRenderer(size: .init(width: 48, height: 64)).image { context in
            UIColor(hue: hue, saturation: 0.8, brightness: 0.7, alpha: 1).setFill()
            context.fill(.init(x: 0, y: 0, width: 48, height: 64))
        }
        let bytes = try #require(image.jpegData(compressionQuality: 0.82))
        let workspace = try await store.beginImport()
        let filename = "app116-generated.jpg"
        try bytes.write(to: workspace.directory.appendingPathComponent(filename), options: .atomic)
        let id = UUID()
        let date = Date(timeIntervalSince1970: 1_788_585_600)
        let prepared = PreparedRawAsset(
            id: id,
            source: .photoLibraryTest,
            kind: .photo,
            importedAt: date,
            capturedAt: date,
            captureTimeTrust: .photoLibraryAsset,
            captureTimeZoneIdentifier: "Asia/Shanghai",
            captureUTCOffsetMinutes: 480,
            sourceAssetIdentifier: nil,
            location: nil,
            localDay: day,
            durationSeconds: nil,
            pixelWidth: 48,
            pixelHeight: 64,
            fileSizeBytes: Int64(bytes.count),
            contentSHA256: PinnedResearchSchema.digest(bytes),
            selectionOrder: 0,
            stagedFilename: filename
        )
        let receipt = try await store.commitImport([prepared], from: workspace)
        return try #require(receipt.importedAssets.first?.id)
    }
}
