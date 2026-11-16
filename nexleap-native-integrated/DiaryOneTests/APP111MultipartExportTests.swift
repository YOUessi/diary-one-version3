import Foundation
import UIKit
import XCTest
@testable import DiaryOneInternal

private enum APP111CaptureTransportError: Error {
    case invalidSequence
    case captureComplete
}

private actor APP111CaptureTransport {
    struct Snapshot: Sendable {
        let getCount: Int
        let postCount: Int
        let post: URLRequest?
    }

    private let sealedServiceInfo: Data
    private var getCount = 0
    private var postCount = 0
    private var post: URLRequest?

    init(sealedServiceInfo: Data) {
        self.sealedServiceInfo = sealedServiceInfo
    }

    func perform(_ request: URLRequest, limit: Int) throws -> ResearchHTTPResponse {
        guard limit == 64 * 1_024 else { throw APP111CaptureTransportError.invalidSequence }
        if request.httpMethod == "GET" {
            guard getCount == 0, postCount == 0, post == nil,
                  request.url?.path == "/v1/service-info",
                  request.httpBody == nil, request.httpBodyStream == nil else {
                throw APP111CaptureTransportError.invalidSequence
            }
            getCount = 1
            return .init(status: 200, contentType: "application/json", body: sealedServiceInfo)
        }
        guard request.httpMethod == "POST", request.url?.path == "/v1/jobs",
              getCount == 1, postCount == 0, post == nil,
              request.httpBody != nil, request.httpBodyStream == nil else {
            throw APP111CaptureTransportError.invalidSequence
        }
        postCount = 1
        post = request
        // Prove capture at the production dispatch boundary without inventing a POST response.
        throw APP111CaptureTransportError.captureComplete
    }

    func snapshot() -> Snapshot {
        .init(getCount: getCount, postCount: postCount, post: post)
    }
}

private struct APP111ProducerMetadata: Encodable {
    let artifact_kind: String
    let generation_path: String
    let synthetic_fixture: APP111SyntheticFixtureMetadata
    let contract: APP111ContractMetadata
    let request: APP111RequestMetadata
    let context: APP111ByteMetadata
    let manifest: APP111ManifestMetadata
    let frames: [APP111FrameMetadata]
    let counts: APP111CountMetadata
    let capture: APP111CaptureMetadata
}

private struct APP111SyntheticFixtureMetadata: Encodable {
    let kind: String
    let source_identity: String
    let jpeg_count: Int
    let width: Int
    let height: Int
}

private struct APP111ContractMetadata: Encodable {
    let contract_id: String
    let processing_profile_id: String
    let processing_profile_sha256: String
    let algorithm_source_sha256: String
    let result_schema_sha256: String
    let profile_max_result_bytes: Int
    let principal_id: String
    let service_scope_id: String
}

private struct APP111RequestMetadata: Encodable {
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

private struct APP111ByteMetadata: Encodable {
    let sha256: String
    let bytes: Int
}

private struct APP111ManifestMetadata: Encodable {
    let relative_path: String
    let sha256: String
    let bytes: Int
}

private struct APP111FrameMetadata: Encodable {
    let frame_id: String
    let relative_path: String
    let sha256: String
    let bytes: Int
}

private struct APP111CountMetadata: Encodable {
    let asset_count: Int
    let frame_count: Int
    let input_part_count: Int
    let multipart_part_count: Int
}

private struct APP111CaptureMetadata: Encodable {
    let transport: String
    let request_sequence: [String]
    let get_count: Int
    let post_count: Int
    let user_media_used: Bool
    let network_performed: Bool
    let credentials_exported: Bool
    let post_response_fabricated: Bool
}

/// APP111 synthetic proof. The one-command gate selects this method when exporting.
final class APP111MultipartExportTests: XCTestCase {
    private static let serviceInfoSHA256 = "578d53caf8b4170c3faac35201ef3b0a7ff69bfc13673852f996c5f67f417ba5"
    private static let processingProfileSHA256 = "4c64b0eb3150a0a107a440df607b7be0c13c9bb6eab6ef77091e2233a5c7d7d0"
    private static let generationPath = "ResearchEvidencePackageBuilder.r2 -> checkedPayload -> JobServiceContext.make -> JobServiceClient.preflight -> JobServiceClient.submit"

    func testExportActualR2JobMultipart() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("APP111-Multipart-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let serviceInfoURL = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "V02ServiceInfo_valid", withExtension: "json"))
        let serviceInfo = try Data(contentsOf: serviceInfoURL)
        guard PinnedResearchSchema.digest(serviceInfo) == Self.serviceInfoSHA256 else {
            XCTFail("sealed service-info fixture changed")
            return
        }

        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library", isDirectory: true))
        let selectedIDs = [UUID(), UUID()]
        try await importSyntheticJPEGs(selectedIDs, into: store)
        let package = try await ResearchEvidencePackageBuilder(
            baseURL: root, store: store, revision: .r2
        ).build(selectedIDs: selectedIDs)
        let payload = try await package.checkedPayload(selectedIDs: selectedIDs, store: store)

        let origin = try XCTUnwrap(URL(string: "https://app111-capture.invalid"))
        let authorization = try JobServiceAuthorization(
            authorizedOrigin: origin,
            contractID: JobServiceValidation.contractV02,
            principalID: "be005-fixture-principal-001",
            serviceScopeID: "be005-r2-fixture-scope-001",
            algorithmSourceSHA256: ResearchAlgorithmRevision.r2.sourceSHA256,
            processingProfileID: "be005_r2_v163_fixture_v1",
            resultSchemaSHA256: ResearchAlgorithmRevision.r2.outputSHA256,
            profileMaxResultBytes: 1_048_576
        )
        let context = try JobServiceContext.make(
            authorization: authorization, clientAttemptID: UUID(), payload: payload)
        let capture = APP111CaptureTransport(sealedServiceInfo: serviceInfo)
        let localPlaceholder = "app111-local-" + UUID().uuidString.lowercased()
        let client = JobServiceClient(
            config: try ResearchServiceConfiguration(baseURL: origin, bearerToken: localPlaceholder),
            authorization: authorization,
            transport: .init(perform: { try await capture.perform($0, limit: $1) })
        )

        let preflight = try await client.preflight()
        do {
            _ = try await client.submit(checkedPayload: payload, context: context, preflight: preflight)
            XCTFail("POST capture must terminate with the local sentinel")
            return
        } catch APP111CaptureTransportError.captureComplete {
            // Expected: the exact production-built URLRequest reached the injected transport.
        } catch {
            XCTFail("unexpected error before capture completion: \(type(of: error))")
            return
        }

        let snapshot = await capture.snapshot()
        XCTAssertEqual(snapshot.getCount, 1)
        XCTAssertEqual(snapshot.postCount, 1)
        let request = try XCTUnwrap(snapshot.post)
        let body = try XCTUnwrap(request.httpBody)
        let contentType = try XCTUnwrap(request.value(forHTTPHeaderField: "Content-Type"))
        let contentTypeData = try XCTUnwrap(contentType.data(using: .ascii))
        let contentLength = try XCTUnwrap(Int(try XCTUnwrap(
            request.value(forHTTPHeaderField: "Content-Length"))))
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/v1/jobs")
        XCTAssertEqual(contentLength, body.count)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Diary-Expected-Principal"), authorization.principalID)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Diary-Expected-Scope"), authorization.serviceScopeID)
        XCTAssertNil(request.httpBodyStream)

        let boundaryPrefix = "multipart/form-data; boundary="
        guard contentType.hasPrefix(boundaryPrefix) else {
            XCTFail("missing multipart boundary")
            return
        }
        let boundary = String(contentType.dropFirst(boundaryPrefix.count))
        let contextData = try exactContextBytes(in: body, boundary: boundary)
        XCTAssertEqual(try JSONDecoder().decode(JobServiceContext.self, from: contextData), context)
        let closingBoundary = Data("--\(boundary)--\r\n".utf8)
        guard body.count >= closingBoundary.count else {
            XCTFail("multipart body is shorter than its closing boundary")
            return
        }
        XCTAssertEqual(
            body.subdata(in: (body.count - closingBoundary.count)..<body.count),
            closingBoundary
        )
        let manifestJSON = try JSONDecoder().decode(ResearchJSONValue.self, from: payload.request.manifestData)
        let assets = try manifestJSON.list("assets")
        let manifestFrames = try assets.flatMap { try $0.list("frames") }
        guard assets.count == 2, payload.parts.count == manifestFrames.count + 1,
              payload.parts.first?.relativePath == "bundle.json",
              payload.parts.first?.data == payload.request.manifestData else {
            XCTFail("unexpected generated input inventory")
            return
        }
        var frames: [APP111FrameMetadata] = []
        for (index, frame) in manifestFrames.enumerated() {
            let part = payload.parts[index + 1]
            let frameID = try frame.text("frame_id")
            let relativePath = try frame.text("relative_path")
            let sha256 = try frame.text("sha256")
            guard part.relativePath == relativePath,
                  PinnedResearchSchema.digest(part.data) == sha256 else {
                XCTFail("generated frame inventory is not byte-bound")
                return
            }
            frames.append(.init(frame_id: frameID, relative_path: relativePath,
                                sha256: sha256, bytes: part.data.count))
        }

        let producer = APP111ProducerMetadata(
            artifact_kind: "AppSyntheticMultipartProducerV1",
            generation_path: Self.generationPath,
            synthetic_fixture: .init(kind: "SOLID_COLOR_JPEG", source_identity: "PHOTO_LIBRARY_TEST",
                                     jpeg_count: 2, width: 20, height: 20),
            contract: .init(
                contract_id: authorization.contractID,
                processing_profile_id: authorization.processingProfileID,
                processing_profile_sha256: Self.processingProfileSHA256,
                algorithm_source_sha256: authorization.algorithmSourceSHA256,
                result_schema_sha256: authorization.resultSchemaSHA256,
                profile_max_result_bytes: try XCTUnwrap(authorization.profileMaxResultBytes),
                principal_id: authorization.principalID,
                service_scope_id: authorization.serviceScopeID
            ),
            request: .init(
                method: "POST", path: "/v1/jobs", body_file: "request.multipart",
                body_sha256: PinnedResearchSchema.digest(body), body_bytes: body.count,
                content_type_file: "content_type.txt",
                content_type_sha256: PinnedResearchSchema.digest(contentTypeData),
                content_type_bytes: contentTypeData.count, content_length: contentLength,
                boundary: boundary,
                client_attempt_id: context.clientAttemptID.uuidString.lowercased()
            ),
            context: .init(sha256: PinnedResearchSchema.digest(contextData), bytes: contextData.count),
            manifest: .init(relative_path: "bundle.json", sha256: payload.request.manifestSHA256,
                            bytes: payload.request.manifestData.count),
            frames: frames,
            counts: .init(asset_count: assets.count, frame_count: frames.count,
                          input_part_count: payload.parts.count,
                          multipart_part_count: payload.parts.count + 1),
            capture: .init(
                transport: "INJECTED_CAPTURE_THEN_THROW_SENTINEL",
                request_sequence: ["GET /v1/service-info", "POST /v1/jobs"],
                get_count: snapshot.getCount, post_count: snapshot.postCount,
                user_media_used: false, network_performed: false,
                credentials_exported: false, post_response_fabricated: false
            )
        )
        let producerData = try encode(producer)
        for artifact in [body, contentTypeData, producerData] {
            for forbidden in ["Authorization", "Bearer ", "Cookie", localPlaceholder] {
                guard !containsASCIIInsensitive(artifact, forbidden) else {
                    XCTFail("attachment candidate contains forbidden credential material")
                    return
                }
            }
        }
        addKeepAlways(body, name: "request.multipart")
        addKeepAlways(contentTypeData, name: "content_type.txt")
        addKeepAlways(producerData, name: "producer_meta.json")
    }

    private func importSyntheticJPEGs(_ ids: [UUID], into store: FileRawAssetStore) async throws {
        let workspace = try await store.beginImport()
        var prepared: [PreparedRawAsset] = []
        for (index, id) in ids.enumerated() {
            let data = try await syntheticJPEG(index)
            let filename = "app111-solid-\(index).jpg"
            try data.write(to: workspace.directory.appendingPathComponent(filename), options: .atomic)
            let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(index))
            prepared.append(.init(
                id: id, source: .photoLibraryTest, kind: .photo,
                importedAt: date, capturedAt: date,
                captureTimeTrust: .photoLibraryAsset,
                captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
                sourceAssetIdentifier: nil, location: nil,
                localDay: LocalDay(date: date, timeZone: .gmt), durationSeconds: nil,
                pixelWidth: 20, pixelHeight: 20, fileSizeBytes: Int64(data.count),
                contentSHA256: PinnedResearchSchema.digest(data),
                selectionOrder: index, stagedFilename: filename
            ))
        }
        _ = try await store.commitImport(prepared, from: workspace)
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
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.8))
    }

    private func exactContextBytes(in body: Data, boundary: String) throws -> Data {
        let prefix = Data(("--\(boundary)\r\n" +
            "Content-Disposition: form-data; name=\"request_context\"\r\n" +
            "Content-Type: application/json\r\n\r\n").utf8)
        let manifestStart = Data(("\r\n--\(boundary)\r\n" +
            "Content-Disposition: form-data; name=\"manifest\"; filename=\"bundle.json\"\r\n" +
            "Content-Type: application/json\r\n\r\n").utf8)
        guard body.starts(with: prefix), let range = body.range(of: manifestStart),
              range.lowerBound >= prefix.count else {
            throw APP111CaptureTransportError.invalidSequence
        }
        return body.subdata(in: prefix.count..<range.lowerBound)
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    private func containsASCIIInsensitive(_ data: Data, _ text: String) -> Bool {
        func lowercase(_ byte: UInt8) -> UInt8 {
            (65...90).contains(byte) ? byte + 32 : byte
        }
        let haystack = Data(data.map(lowercase))
        let needle = Data(text.utf8.map(lowercase))
        return haystack.range(of: needle) != nil
    }

    private func addKeepAlways(_ data: Data, name: String) {
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.data")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
