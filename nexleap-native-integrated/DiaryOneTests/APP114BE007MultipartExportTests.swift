import Foundation
import UIKit
import XCTest
@testable import DiaryOneInternal

private enum APP114CaptureError: Error {
    case invalid(String)
    case captureComplete
}

private actor APP114CaptureTransport {
    struct Snapshot: Sendable {
        let getCount: Int
        let postCount: Int
        let post: URLRequest?
    }

    private let serviceInfo: Data
    private var getCount = 0
    private var postCount = 0
    private var post: URLRequest?

    init(serviceInfo: Data) {
        self.serviceInfo = serviceInfo
    }

    func perform(_ request: URLRequest, limit: Int) throws -> ResearchHTTPResponse {
        guard limit == 64 * 1_024 else { throw APP114CaptureError.invalid("wire limit") }
        if request.httpMethod == "GET" {
            guard getCount == 0, postCount == 0, post == nil,
                  request.url?.absoluteString == "https://app114-be007-capture.invalid/v1/service-info",
                  request.httpBody == nil, request.httpBodyStream == nil else {
                throw APP114CaptureError.invalid("GET sequence")
            }
            getCount = 1
            return .init(status: 200, contentType: "application/json", body: serviceInfo)
        }
        guard request.httpMethod == "POST",
              request.url?.absoluteString == "https://app114-be007-capture.invalid/v1/jobs",
              getCount == 1, postCount == 0, post == nil,
              request.httpBody != nil, request.httpBodyStream == nil else {
            throw APP114CaptureError.invalid("POST sequence")
        }
        postCount = 1
        post = request
        // Capture at the production dispatch boundary. No response is invented.
        throw APP114CaptureError.captureComplete
    }

    func snapshot() -> Snapshot {
        .init(getCount: getCount, postCount: postCount, post: post)
    }
}

private struct APP114MultipartPart {
    let name: String
    let filename: String?
    let contentType: String
    let data: Data
}

private struct APP114ByteMetadata: Encodable {
    let bytes: Int
    let sha256: String
}

private struct APP114SourceHandoffMetadata: Encodable {
    let directory: String
    let generator_commit: String
    let acceptance_commit: String
    let acceptance_tag: String
    let acceptance_tag_object: String
    let request: APP114ByteMetadata
    let content_type: APP114ByteMetadata
    let meta: APP114ByteMetadata
    let inventory: APP114ByteMetadata
    let context: APP114ByteMetadata
    let client_attempt_id: String
    let boundary: String
    let payload_byte_equal_to_app112: Bool
    let old_full_request_reused_or_relabelled: Bool
}

private struct APP114SyntheticOriginalMetadata: Encodable {
    let asset_id: String
    let bytes: Int
    let sha256: String
    let selection_order: Int
}

private struct APP114SyntheticFixtureMetadata: Encodable {
    let kind: String
    let source_identity: String
    let width: Int
    let height: Int
    let originals: [APP114SyntheticOriginalMetadata]
}

private struct APP114ContractMetadata: Encodable {
    let contract_id: String
    let algorithm_revision: String
    let bundle_version: String
    let processing_profile_id: String
    let be007_input_profile_sha256: String
    let algorithm_source_sha256: String
    let input_schema_sha256: String
    let result_schema_sha256: String
    let profile_max_result_bytes: Int
    let principal_id: String
    let service_scope_id: String
    let deployment_id: String
    let service_info_bytes: Int
    let service_info_sha256: String
}

private struct APP114RequestMetadata: Encodable {
    let method: String
    let path: String
    let body_file: String
    let body_sha256: String
    let body_bytes: Int
    let content_type_file: String
    let content_type_sha256: String
    let content_type_bytes: Int
    let content_length: Int
    let boundary: String
    let client_attempt_id: String
}

private struct APP114ManifestMetadata: Encodable {
    let relative_path: String
    let sha256: String
    let bytes: Int
    let exactly_matches_app112: Bool
}

private struct APP114FrameMetadata: Encodable {
    let frame_id: String
    let relative_path: String
    let sha256: String
    let bytes: Int
    let exactly_matches_app112: Bool
}

private struct APP114CountMetadata: Encodable {
    let asset_count: Int
    let frame_count: Int
    let input_part_count: Int
    let multipart_part_count: Int
}

private struct APP114ReceiptReconstructionMetadata: Encodable {
    let method: String
    let session_id: String
    let package_directory_component: String
    let temporary_root_resolved: Bool
    let private_initializer_relaxed: Bool
    let builder_rerun: Bool
}

private struct APP114CaptureMetadata: Encodable {
    let transport: String
    let request_sequence: [String]
    let get_count: Int
    let post_count: Int
    let user_media_used: Bool
    let network_performed: Bool
    let credentials_exported: Bool
    let post_response_exists: Bool
    let post_response_fabricated: Bool
    let backend_response_used: Bool
    let backend_202_proven: Bool
    let manifest_or_frame_reencoded_or_rerendered: Bool
    let response_artifact_exported: Bool
}

private struct APP114ProducerMetadata: Encodable {
    let artifact_kind: String
    let generation_path: String
    let source_handoff: APP114SourceHandoffMetadata
    let synthetic_fixture: APP114SyntheticFixtureMetadata
    let contract: APP114ContractMetadata
    let request: APP114RequestMetadata
    let context: APP114ByteMetadata
    let manifest: APP114ManifestMetadata
    let frames: [APP114FrameMetadata]
    let counts: APP114CountMetadata
    let receipt_reconstruction: APP114ReceiptReconstructionMetadata
    let capture: APP114CaptureMetadata
}

/// Mirror only the synthesized Codable field names. Decoding still passes through
/// ResearchEvidenceReceipt and its production reopen validation.
private struct APP114ReceiptSeed: Encodable {
    let schemaVersion: Int
    let revision: ResearchAlgorithmRevision
    let packageID: UUID
    let sessionID: String
    let manifestSHA256: String
    let manifestByteCount: Int
    let sourceSnapshots: [RawAsset]
    let budget: ResearchEvidenceBudget
}

/// APP114-A captures one BE007-identity request without a Backend response.
final class APP114BE007MultipartExportTests: XCTestCase {
    private static let generationPath = "STRICT_PARSE_APP112_BYTES_TO_ISOLATED_PACKAGE -> ResearchEvidencePackage.reopen -> checkedPayload -> JobServiceContext.make -> JobServiceClient.preflight -> JobServiceClient.submit -> INJECTED_CAPTURE_SENTINEL"
    private static let sourceDirectory = "docs/checkpoints/evidence/APP-ENG-112/AppSyntheticMultipartHandoffV1-3539a91d-3939-45c2-a32c-f7c6c4954db1"
    private static let oldRequestSHA256 = "1c5a64f371c560651f1ca64cc02120d47a55efed25465d5c0c07ea3fdf58b47b"
    private static let oldContentTypeSHA256 = "21cc315599ae73b0c1d79200fe55bfa9fe64643a73c499657f04131238e242b8"
    private static let oldMetaSHA256 = "c56d3e67783d77e8dcb18b7028651821d08d60aba7889db7081b224a40597f75"
    private static let oldInventorySHA256 = "16fe4429489bd35edb71a3ce71aa17c2bdee20dae97f9e062329b97f25854401"
    private static let oldContextSHA256 = "b6c2fcf91762b6f205c08adf8d5de0110598cdd812e94609e1085ce9b07f4283"
    private static let manifestSHA256 = "71afec05970241de7b88cbd80fc8b2d530a4c8258ec8766bc05a71bcf6a555ef"
    private static let frameSHA256 = [
        "40f1f7187f96a1a16c6bb4c274023d26e5974b59d546f83523e41cecce40adbe",
        "578821aaac4778a3fc56c1ce8ce0faf81ca8fb9f9debea87d7ce421f2faabfcd"
    ]
    private static let originalSHA256 = [
        "8a000e0c7b257f26891f83f56b90503a93e7666ca686ba5b61b8257d7acc2f5a",
        "0474e5db31f548843ae6f50951374fdbbf933976579e176f7007db4635481423"
    ]
    private static let assetIDs = [
        UUID(uuidString: "b885819d-646f-4639-95b7-7189cc6e4a48")!,
        UUID(uuidString: "f704711b-aef8-43bc-bbc9-57a738468bb0")!
    ]
    private static let frameIDs = [
        "frame_b885819d-646f-4639-95b7-7189cc6e4a48_00",
        "frame_f704711b-aef8-43bc-bbc9-57a738468bb0_00"
    ]
    private static let framePaths = [
        "evidence/asset_b885819d-646f-4639-95b7-7189cc6e4a48/frame_00.jpg",
        "evidence/asset_f704711b-aef8-43bc-bbc9-57a738468bb0/frame_00.jpg"
    ]
    private static let oldAttemptID = UUID(uuidString: "3539a91d-3939-45c2-a32c-f7c6c4954db1")!
    private static let sessionID = "cc6c5fdf-026b-4af6-8280-3cb320924e7f"
    private static let packageDirectoryComponent = "CC6C5FDF-026B-4AF6-8280-3CB320924E7F"
    private static let oldBoundary = "DiaryOneJobs-5245C0E3-D926-4EF5-A143-01648CE3D01D"

    @MainActor
    func testExportExactAPP112PayloadUnderBE007Identity() async throws {
        let oldRequest = try fixture("APP114_APP112_reference_request", extension: "multipart")
        let oldContentType = try fixture("APP114_APP112_reference_content_type", extension: "txt")
        let serviceInfo = try fixture("BE007ServiceInfo_valid", extension: "json")
        try require(oldRequest.count == 31_456 && digest(oldRequest) == Self.oldRequestSHA256,
                    "APP112 request fixture")
        try require(oldContentType.count == 79 && digest(oldContentType) == Self.oldContentTypeSHA256,
                    "APP112 content type fixture")
        try require(serviceInfo.count == 703 && digest(serviceInfo) == "ea509a4c52479704f481a7fc23e0f48aba1ad85268624b7a1ce9fcc1daf530a5",
                    "BE007 service-info fixture")

        let oldBoundary = try boundary(from: oldContentType)
        try require(oldBoundary == Self.oldBoundary, "APP112 boundary")
        let oldParts = try parseMultipart(oldRequest, boundary: oldBoundary)
        try require(oldParts.count == 4, "APP112 multipart count")
        try require(oldParts[0].name == "request_context" && oldParts[0].filename == nil &&
                    oldParts[0].contentType == "application/json", "APP112 context headers")
        try require(oldParts[1].name == "manifest" && oldParts[1].filename == "bundle.json" &&
                    oldParts[1].contentType == "application/json", "APP112 manifest headers")
        try require(oldParts[0].data.count == 920 && digest(oldParts[0].data) == Self.oldContextSHA256,
                    "APP112 context bytes")
        try require(oldParts[1].data.count == 2_550 && digest(oldParts[1].data) == Self.manifestSHA256,
                    "APP112 manifest bytes")
        for index in 0..<2 {
            try require(oldParts[index + 2].name == Self.frameIDs[index] &&
                        oldParts[index + 2].filename == Self.frameIDs[index] + ".jpg" &&
                        oldParts[index + 2].contentType == "image/jpeg" &&
                        oldParts[index + 2].data.count == 13_581 &&
                        digest(oldParts[index + 2].data) == Self.frameSHA256[index],
                        "APP112 frame \(index)")
        }

        let oldAuthorization = try JobServiceAuthorization(
            authorizedOrigin: try requireURL("https://app112-reference.invalid"),
            contractID: JobServiceValidation.contractV02,
            principalID: "be005-fixture-principal-001",
            serviceScopeID: "be005-r2-fixture-scope-001",
            algorithmSourceSHA256: ResearchAlgorithmRevision.r2.sourceSHA256,
            processingProfileID: "be005_r2_v163_fixture_v1",
            resultSchemaSHA256: ResearchAlgorithmRevision.r2.outputSHA256,
            profileMaxResultBytes: 1_048_576
        )
        let oldContext = try JSONDecoder().decode(JobServiceContext.self, from: oldParts[0].data)
        try oldContext.validate(authorization: oldAuthorization)
        try require(oldContext.clientAttemptID == Self.oldAttemptID && oldContext.priorAttemptID == nil &&
                    oldContext.manifestSHA256 == Self.manifestSHA256,
                    "APP112 context binding")
        let expectedOldParts = [
            JobServicePart(relativePath: "bundle.json", sha256: Self.manifestSHA256, byteCount: 2_550),
            JobServicePart(relativePath: Self.framePaths[0], sha256: Self.frameSHA256[0], byteCount: 13_581),
            JobServicePart(relativePath: Self.framePaths[1], sha256: Self.frameSHA256[1], byteCount: 13_581)
        ].sorted { $0.relativePath.utf8.lexicographicallyPrecedes($1.relativePath.utf8) }
        try require(oldContext.parts == expectedOldParts, "APP112 exact sorted context parts")

        let manifestData = oldParts[1].data
        let manifest = try JSONDecoder().decode(ResearchJSONValue.self, from: manifestData)
        let assets = try manifest.list("assets")
        let manifestFrames = try assets.flatMap { try $0.list("frames") }
        try require(assets.count == 2 && manifestFrames.count == 2, "APP112 manifest inventory")
        let requestSnapshot = try X02V041ResearchAdapter(revision: .r2).prepareRequest(
            manifestData: manifestData, expectedRawAssetIDs: Set(Self.assetIDs))
        try require(requestSnapshot.sessionID == Self.sessionID, "APP112 manifest session")
        for index in 0..<2 {
            try require(try assets[index].text("asset_id") == "asset_" + Self.assetIDs[index].uuidString.lowercased(),
                        "APP112 asset order \(index)")
            try require(try assets[index].integer("original_bytes") == 861 &&
                        (try assets[index].text("original_sha256")) == Self.originalSHA256[index],
                        "APP112 original descriptor \(index)")
            try require(try manifestFrames[index].text("frame_id") == Self.frameIDs[index] &&
                        (try manifestFrames[index].text("relative_path")) == Self.framePaths[index] &&
                        (try manifestFrames[index].text("sha256")) == Self.frameSHA256[index],
                        "APP112 frame descriptor \(index)")
        }

        let resolvedTemporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        try require(resolvedTemporary == resolvedTemporary.resolvingSymlinksInPath(), "resolved temporary root")
        let root = resolvedTemporary.appendingPathComponent("APP114-BE007-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let packageDirectory = root.appendingPathComponent(Self.packageDirectoryComponent, isDirectory: true)
        try FileManager.default.createDirectory(at: packageDirectory, withIntermediateDirectories: false)
        try writePackagePart(manifestData, relativePath: "bundle.json", root: packageDirectory)
        for index in 0..<2 {
            try writePackagePart(oldParts[index + 2].data, relativePath: Self.framePaths[index], root: packageDirectory)
        }

        let library = FileRawAssetStore(rootURL: root.appendingPathComponent("library", isDirectory: true))
        let sources = try await importSyntheticOriginals(into: library)
        var budget = ResearchEvidenceBudget()
        budget.maxAssets = 2
        budget.maxOriginalBytes = 1_024 * 1_024
        budget.maxFrames = 2
        budget.maxPayloadBytes = 29_712
        let packageID = try requireUUID(Self.sessionID)
        let receiptSeed = APP114ReceiptSeed(
            schemaVersion: 1, revision: .r2, packageID: packageID, sessionID: Self.sessionID,
            manifestSHA256: Self.manifestSHA256, manifestByteCount: manifestData.count,
            sourceSnapshots: sources, budget: budget
        )
        let receipt = try JSONDecoder().decode(ResearchEvidenceReceipt.self, from: encode(receiptSeed))
        let package = try ResearchEvidencePackage.reopen(directory: packageDirectory, receipt: receipt)
        let payload = try await package.checkedPayload(selectedIDs: Self.assetIDs, store: library)
        try require(payload.request.manifestData == manifestData && payload.request.revision == .r2 &&
                    payload.parts.map(\.relativePath) == ["bundle.json"] + Self.framePaths &&
                    payload.parts.map(\.data) == [manifestData, oldParts[2].data, oldParts[3].data] &&
                    payload.totalBytes == 29_712,
                    "reopened exact APP112 payload")

        let origin = try requireURL("https://app114-be007-capture.invalid")
        let authorization = try JobServiceAuthorization(
            authorizedOrigin: origin,
            contractID: JobServiceValidation.contractV02,
            principalID: "be007-app112-synthetic-principal-001",
            serviceScopeID: "be007-app112-admission-scope-001",
            algorithmSourceSHA256: ResearchAlgorithmRevision.r2.sourceSHA256,
            processingProfileID: "be007_app112_synthetic_admission_v1",
            resultSchemaSHA256: ResearchAlgorithmRevision.r2.outputSHA256,
            profileMaxResultBytes: 1_048_576
        )
        let attemptID = UUID()
        try require(attemptID != Self.oldAttemptID, "fresh client attempt")
        let context = try JobServiceContext.make(authorization: authorization, clientAttemptID: attemptID, payload: payload)
        let capture = APP114CaptureTransport(serviceInfo: serviceInfo)
        let localPlaceholder = "app114-local-" + UUID().uuidString.lowercased()
        let client = JobServiceClient(
            config: try ResearchServiceConfiguration(baseURL: origin, bearerToken: localPlaceholder),
            authorization: authorization,
            transport: .init(perform: { try await capture.perform($0, limit: $1) })
        )
        let preflight = try await client.preflight()
        do {
            _ = try await client.submit(checkedPayload: payload, context: context, preflight: preflight)
            throw APP114CaptureError.invalid("POST unexpectedly returned")
        } catch APP114CaptureError.captureComplete {
            // Expected: no fabricated response crosses back into JobServiceClient.
        }

        let snapshot = await capture.snapshot()
        try require(snapshot.getCount == 1 && snapshot.postCount == 1, "capture counts")
        guard let post = snapshot.post, let body = post.httpBody,
              let contentType = post.value(forHTTPHeaderField: "Content-Type"),
              let contentTypeData = contentType.data(using: .ascii),
              let contentLengthText = post.value(forHTTPHeaderField: "Content-Length"),
              let contentLength = Int(contentLengthText) else {
            throw APP114CaptureError.invalid("captured request fields")
        }
        try require(post.httpMethod == "POST" && post.url?.path == "/v1/jobs" &&
                    post.httpBodyStream == nil && contentLength == body.count,
                    "captured request shape")
        try require(post.value(forHTTPHeaderField: "Accept") == "application/json" &&
                    post.value(forHTTPHeaderField: "Cache-Control") == "no-store" &&
                    post.value(forHTTPHeaderField: "Authorization") == "Bearer " + localPlaceholder &&
                    post.value(forHTTPHeaderField: "X-Diary-Expected-Principal") == authorization.principalID &&
                    post.value(forHTTPHeaderField: "X-Diary-Expected-Scope") == authorization.serviceScopeID,
                    "captured request headers")

        let newBoundary = try boundary(from: contentTypeData)
        try require(newBoundary != oldBoundary && contentTypeData != oldContentType && body != oldRequest,
                    "new BE007 wire identity")
        let parts = try parseMultipart(body, boundary: newBoundary)
        try require(parts.count == 4 && parts[0].name == "request_context" && parts[0].filename == nil &&
                    parts[0].contentType == "application/json", "new context part")
        let decodedContext = try JSONDecoder().decode(JobServiceContext.self, from: parts[0].data)
        try require(decodedContext == context && parts[0].data != oldParts[0].data,
                    "new context bytes")
        try require(parts[1].name == "manifest" && parts[1].filename == "bundle.json" &&
                    parts[1].contentType == "application/json" && parts[1].data == manifestData,
                    "new manifest exact bytes")
        for index in 0..<2 {
            try require(parts[index + 2].name == Self.frameIDs[index] &&
                        parts[index + 2].filename == Self.frameIDs[index] + ".jpg" &&
                        parts[index + 2].contentType == "image/jpeg" &&
                        parts[index + 2].data == oldParts[index + 2].data,
                        "new frame exact bytes \(index)")
        }

        let producer = APP114ProducerMetadata(
            artifact_kind: "AppBE007SyntheticMultipartProducerV1",
            generation_path: Self.generationPath,
            source_handoff: .init(
                directory: Self.sourceDirectory,
                generator_commit: "811658a70e0aa54ccd3b25807e91b8dbd56bb9ee",
                acceptance_commit: "292804ae5142aed69001036168790c16dc24bba9",
                acceptance_tag: "app-v02-multipart-parser-gate-20260905",
                acceptance_tag_object: "373064c99a2c78ab974c1a4aae212d7769cce021",
                request: .init(bytes: 31_456, sha256: Self.oldRequestSHA256),
                content_type: .init(bytes: 79, sha256: Self.oldContentTypeSHA256),
                meta: .init(bytes: 2_886, sha256: Self.oldMetaSHA256),
                inventory: .init(bytes: 574, sha256: Self.oldInventorySHA256),
                context: .init(bytes: 920, sha256: Self.oldContextSHA256),
                client_attempt_id: Self.oldAttemptID.uuidString.lowercased(), boundary: oldBoundary,
                payload_byte_equal_to_app112: true, old_full_request_reused_or_relabelled: false
            ),
            synthetic_fixture: .init(
                kind: "SOLID_COLOR_JPEG", source_identity: "PHOTO_LIBRARY_TEST", width: 20, height: 20,
                originals: Self.assetIDs.enumerated().map { index, id in
                    .init(asset_id: id.uuidString.lowercased(), bytes: 861,
                          sha256: Self.originalSHA256[index], selection_order: index)
                }
            ),
            contract: .init(
                contract_id: authorization.contractID, algorithm_revision: "r2",
                bundle_version: ResearchAlgorithmRevision.r2.bundleVersion,
                processing_profile_id: authorization.processingProfileID,
                be007_input_profile_sha256: "5f928bbc7a0c27d4d06263e7bc5777ab7d8f10bf656544d915a4be88eab5cc48",
                algorithm_source_sha256: authorization.algorithmSourceSHA256,
                input_schema_sha256: ResearchAlgorithmRevision.r2.inputSHA256,
                result_schema_sha256: authorization.resultSchemaSHA256,
                profile_max_result_bytes: authorization.profileMaxResultBytes!,
                principal_id: authorization.principalID, service_scope_id: authorization.serviceScopeID,
                deployment_id: "be007-app112-offline-admission-001",
                service_info_bytes: serviceInfo.count, service_info_sha256: digest(serviceInfo)
            ),
            request: .init(
                method: "POST", path: "/v1/jobs", body_file: "request.multipart",
                body_sha256: digest(body), body_bytes: body.count,
                content_type_file: "content_type.txt", content_type_sha256: digest(contentTypeData),
                content_type_bytes: contentTypeData.count, content_length: contentLength,
                boundary: newBoundary, client_attempt_id: attemptID.uuidString.lowercased()
            ),
            context: .init(bytes: parts[0].data.count, sha256: digest(parts[0].data)),
            manifest: .init(relative_path: "bundle.json", sha256: Self.manifestSHA256,
                            bytes: manifestData.count, exactly_matches_app112: true),
            frames: (0..<2).map { index in
                .init(frame_id: Self.frameIDs[index], relative_path: Self.framePaths[index],
                      sha256: Self.frameSHA256[index], bytes: oldParts[index + 2].data.count,
                      exactly_matches_app112: true)
            },
            counts: .init(asset_count: assets.count, frame_count: manifestFrames.count,
                          input_part_count: payload.parts.count, multipart_part_count: parts.count),
            receipt_reconstruction: .init(
                method: "TEST_OWNED_MIRROR_CODABLE_SEED_ENCODE_THEN_JSONDECODER_DECODE_RESEARCH_EVIDENCE_RECEIPT",
                session_id: Self.sessionID, package_directory_component: Self.packageDirectoryComponent,
                temporary_root_resolved: true, private_initializer_relaxed: false, builder_rerun: false
            ),
            capture: .init(
                transport: "INJECTED_CAPTURE_THEN_THROW_SENTINEL",
                request_sequence: ["GET /v1/service-info", "POST /v1/jobs"],
                get_count: snapshot.getCount, post_count: snapshot.postCount,
                user_media_used: false, network_performed: false, credentials_exported: false,
                post_response_exists: false, post_response_fabricated: false,
                backend_response_used: false, backend_202_proven: false,
                manifest_or_frame_reencoded_or_rerendered: false, response_artifact_exported: false
            )
        )
        let producerData = try encode(producer)
        for artifact in [body, contentTypeData, producerData] {
            for forbidden in ["Authorization", "Bearer ", "Cookie", localPlaceholder] {
                try require(!containsASCIIInsensitive(artifact, forbidden), "credential marker in attachment")
            }
        }
        addKeepAlways(body, name: "request.multipart")
        addKeepAlways(contentTypeData, name: "content_type.txt")
        addKeepAlways(producerData, name: "producer_meta.json")
    }

    @MainActor
    private func importSyntheticOriginals(into store: FileRawAssetStore) async throws -> [RawAsset] {
        let workspace = try await store.beginImport()
        var prepared: [PreparedRawAsset] = []
        for index in 0..<2 {
            let data = try syntheticJPEG(index)
            try require(data.count == 861 && digest(data) == Self.originalSHA256[index],
                        "synthetic original \(index)")
            let filename = "app114-solid-\(index).jpg"
            try data.write(to: workspace.directory.appendingPathComponent(filename), options: .atomic)
            let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(index))
            prepared.append(.init(
                id: Self.assetIDs[index], source: .photoLibraryTest, kind: .photo,
                importedAt: date, capturedAt: date, captureTimeTrust: .photoLibraryAsset,
                captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
                sourceAssetIdentifier: nil, location: nil,
                localDay: LocalDay(date: date, timeZone: .gmt), durationSeconds: nil,
                pixelWidth: 20, pixelHeight: 20, fileSizeBytes: Int64(data.count),
                contentSHA256: digest(data), selectionOrder: index, stagedFilename: filename
            ))
        }
        let result = try await store.commitImport(prepared, from: workspace)
        try require(result.duplicateCount == 0 && result.importedAssets.count == 2 &&
                    result.importedAssets.map(\.id) == Self.assetIDs,
                    "synthetic ledger")
        return result.importedAssets
    }

    @MainActor
    private func syntheticJPEG(_ index: Int) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20), format: format)
        let image = renderer.image { context in
            (index == 0 ? UIColor.orange : UIColor.blue).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        guard let data = image.jpegData(compressionQuality: 0.8) else {
            throw APP114CaptureError.invalid("synthetic JPEG")
        }
        return data
    }

    private func fixture(_ name: String, extension ext: String) throws -> Data {
        guard let url = Bundle(for: Self.self).url(forResource: name, withExtension: ext) else {
            throw APP114CaptureError.invalid("missing bundled fixture \(name).\(ext)")
        }
        return try Data(contentsOf: url)
    }

    private func writePackagePart(_ data: Data, relativePath: String, root: URL) throws {
        let destination = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
    }

    private func boundary(from contentTypeData: Data) throws -> String {
        try require(contentTypeData.range(of: Data([13])) == nil &&
                    contentTypeData.range(of: Data([10])) == nil, "content type newline")
        guard let contentType = String(data: contentTypeData, encoding: .ascii),
              Data(contentType.utf8) == contentTypeData else {
            throw APP114CaptureError.invalid("content type ASCII")
        }
        let prefix = "multipart/form-data; boundary="
        try require(contentType.hasPrefix(prefix), "content type prefix")
        let boundary = String(contentType.dropFirst(prefix.count))
        try require(!boundary.isEmpty && boundary.utf8.count <= 70 &&
                    boundary.utf8.allSatisfy { byte in
                        (48...57).contains(byte) || (65...90).contains(byte) ||
                        (97...122).contains(byte) || byte == 45
                    }, "multipart boundary")
        return boundary
    }

    private func parseMultipart(_ body: Data, boundary: String) throws -> [APP114MultipartPart] {
        let delimiter = Data(("--" + boundary).utf8)
        let lineEnd = Data("\r\n".utf8)
        let final = Data("--\r\n".utf8)
        let headerEnd = Data("\r\n\r\n".utf8)
        let nextMarker = lineEnd + delimiter
        var cursor = 0
        var parts: [APP114MultipartPart] = []
        while true {
            try require(bodyHasPrefix(body, delimiter, at: cursor), "multipart delimiter")
            cursor += delimiter.count
            if bodyHasPrefix(body, final, at: cursor) {
                cursor += final.count
                break
            }
            try require(bodyHasPrefix(body, lineEnd, at: cursor), "multipart delimiter CRLF")
            cursor += lineEnd.count
            guard let headerRange = body.range(of: headerEnd, options: [], in: cursor..<body.count) else {
                throw APP114CaptureError.invalid("multipart headers")
            }
            let headerData = body.subdata(in: cursor..<headerRange.lowerBound)
            guard let header = String(data: headerData, encoding: .ascii), Data(header.utf8) == headerData else {
                throw APP114CaptureError.invalid("multipart header ASCII")
            }
            let lines = header.components(separatedBy: "\r\n")
            try require(lines.count == 2, "multipart header count")
            let dispositionPrefix = "Content-Disposition: form-data; name=\""
            try require(lines[0].hasPrefix(dispositionPrefix) && lines[0].hasSuffix("\""),
                        "multipart disposition")
            let disposition = String(lines[0].dropFirst(dispositionPrefix.count).dropLast())
            let filenameSeparator = "\"; filename=\""
            let name: String
            let filename: String?
            if let range = disposition.range(of: filenameSeparator) {
                name = String(disposition[..<range.lowerBound])
                filename = String(disposition[range.upperBound...])
            } else {
                name = disposition
                filename = nil
            }
            let typePrefix = "Content-Type: "
            try require(lines[1].hasPrefix(typePrefix), "multipart content type")
            let type = String(lines[1].dropFirst(typePrefix.count))
            try require(!name.isEmpty && name.utf8.allSatisfy(isSafeFieldByte) &&
                        (filename?.utf8.allSatisfy(isSafeFilenameByte) ?? true),
                        "multipart field name")
            let payloadStart = headerRange.upperBound
            guard let markerRange = body.range(of: nextMarker, options: [], in: payloadStart..<body.count) else {
                throw APP114CaptureError.invalid("multipart next delimiter")
            }
            parts.append(.init(name: name, filename: filename, contentType: type,
                               data: body.subdata(in: payloadStart..<markerRange.lowerBound)))
            cursor = markerRange.lowerBound + lineEnd.count
        }
        try require(cursor == body.count, "multipart trailing bytes")
        return parts
    }

    private func bodyHasPrefix(_ body: Data, _ expected: Data, at offset: Int) -> Bool {
        guard offset >= 0, offset <= body.count, expected.count <= body.count - offset else { return false }
        return body.subdata(in: offset..<(offset + expected.count)) == expected
    }

    private func isSafeFieldByte(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte) ||
        byte == 45 || byte == 95
    }

    private func isSafeFilenameByte(_ byte: UInt8) -> Bool {
        isSafeFieldByte(byte) || byte == 46
    }

    private func digest(_ data: Data) -> String {
        PinnedResearchSchema.digest(data)
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    private func require(_ condition: @autoclosure () throws -> Bool, _ label: String) throws {
        guard try condition() else { throw APP114CaptureError.invalid(label) }
    }

    private func requireURL(_ value: String) throws -> URL {
        guard let url = URL(string: value) else { throw APP114CaptureError.invalid("URL") }
        return url
    }

    private func requireUUID(_ value: String) throws -> UUID {
        guard let id = UUID(uuidString: value) else { throw APP114CaptureError.invalid("UUID") }
        return id
    }

    private func containsASCIIInsensitive(_ data: Data, _ text: String) -> Bool {
        func lowercase(_ byte: UInt8) -> UInt8 { (65...90).contains(byte) ? byte + 32 : byte }
        return Data(data.map(lowercase)).range(of: Data(text.utf8.map(lowercase))) != nil
    }

    private func addKeepAlways(_ data: Data, name: String) {
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.data")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
