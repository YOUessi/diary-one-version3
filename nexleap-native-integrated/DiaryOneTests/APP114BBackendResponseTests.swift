import Foundation
import UIKit
import XCTest
@testable import DiaryOneInternal

private final class APP114BFixtureBundle: NSObject {}

private enum APP114BTestError: Error {
    case invalid(String)
}

private struct APP114BMultipartPart {
    let name: String
    let filename: String?
    let contentType: String
    let data: Data
}

private struct APP114BReceiptSeed: Encodable {
    let schemaVersion: Int
    let revision: ResearchAlgorithmRevision
    let packageID: UUID
    let sessionID: String
    let manifestSHA256: String
    let manifestByteCount: Int
    let sourceSnapshots: [RawAsset]
    let budget: ResearchEvidenceBudget
}

private struct APP114BPreparedFixture {
    let root: URL
    let library: FileRawAssetStore
    let package: ResearchEvidencePackage
    let selectedIDs: [UUID]
    let authorization: JobServiceAuthorization
    let context: JobServiceContext
}

private struct APP114BTransportSnapshot: Sendable {
    let methods: [String]
    let paths: [String]
    let postCount: Int
}

/// Closed in-process transport for the exact saved Backend bodies. It cannot
/// create URLSession, a listener, a worker or a model call.
private actor APP114BRecordedTransport {
    private let origin: URL
    private let bearer: String
    private let expectedContext: JobServiceContext
    private let serviceInfo: Data
    private let post202: Data
    private let recoveryAttempt200: Data
    private let recoveryJob200: Data
    private var methods: [String] = []
    private var paths: [String] = []

    init(origin: URL, bearer: String, expectedContext: JobServiceContext,
         serviceInfo: Data, post202: Data, recoveryAttempt200: Data, recoveryJob200: Data) {
        self.origin = origin
        self.bearer = bearer
        self.expectedContext = expectedContext
        self.serviceInfo = serviceInfo
        self.post202 = post202
        self.recoveryAttempt200 = recoveryAttempt200
        self.recoveryJob200 = recoveryJob200
    }

    func perform(_ request: URLRequest, limit: Int) throws -> ResearchHTTPResponse {
        guard limit == 64 * 1_024, request.url?.scheme == "https",
              request.url?.host == origin.host,
              request.value(forHTTPHeaderField: "Accept") == "application/json",
              request.value(forHTTPHeaderField: "Cache-Control") == "no-store",
              request.value(forHTTPHeaderField: "Authorization") == "Bearer " + bearer,
              let method = request.httpMethod, let path = request.url?.path else {
            throw APP114BTestError.invalid("common request envelope")
        }
        methods.append(method)
        paths.append(path)
        switch methods.count {
        case 1:
            guard method == "GET", path == "/v1/service-info",
                  request.httpBody == nil, request.httpBodyStream == nil,
                  request.value(forHTTPHeaderField: "X-Diary-Expected-Principal") == nil,
                  request.value(forHTTPHeaderField: "X-Diary-Expected-Scope") == nil else {
                throw APP114BTestError.invalid("service-info request")
            }
            return .init(status: 200, contentType: "application/json", body: serviceInfo)
        case 2:
            guard method == "POST", path == "/v1/jobs", request.httpBodyStream == nil,
                  request.value(forHTTPHeaderField: "X-Diary-Expected-Principal") == expectedContext.principalID,
                  request.value(forHTTPHeaderField: "X-Diary-Expected-Scope") == expectedContext.serviceScopeID,
                  let body = request.httpBody,
                  request.value(forHTTPHeaderField: "Content-Length") == String(body.count),
                  try decodedContext(request, body: body) == expectedContext else {
                throw APP114BTestError.invalid("jobs POST")
            }
            return .init(status: 202, contentType: "application/json", body: post202)
        case 3:
            guard method == "GET",
                  path == "/v1/attempts/" + expectedContext.clientAttemptID.uuidString.lowercased(),
                  try isBoundBodyFreeGET(request) else {
                throw APP114BTestError.invalid("attempt recovery GET")
            }
            return .init(status: 200, contentType: "application/json", body: recoveryAttempt200)
        case 4:
            guard method == "GET", path == "/v1/jobs/43b2c387-537e-46f6-85e3-1db2ff2c3ccf",
                  try isBoundBodyFreeGET(request) else {
                throw APP114BTestError.invalid("job recovery GET")
            }
            return .init(status: 200, contentType: "application/json", body: recoveryJob200)
        default:
            throw APP114BTestError.invalid("unexpected extra request")
        }
    }

    func snapshot() -> APP114BTransportSnapshot {
        .init(methods: methods, paths: paths, postCount: methods.filter { $0 == "POST" }.count)
    }

    private func isBoundBodyFreeGET(_ request: URLRequest) throws -> Bool {
        request.httpBody == nil && request.httpBodyStream == nil &&
            request.value(forHTTPHeaderField: "X-Diary-Expected-Principal") == expectedContext.principalID &&
            request.value(forHTTPHeaderField: "X-Diary-Expected-Scope") == expectedContext.serviceScopeID
    }

    private func decodedContext(_ request: URLRequest, body: Data) throws -> JobServiceContext {
        let prefix = "multipart/form-data; boundary="
        guard let contentType = request.value(forHTTPHeaderField: "Content-Type"),
              contentType.hasPrefix(prefix) else {
            throw APP114BTestError.invalid("multipart content type")
        }
        let boundary = String(contentType.dropFirst(prefix.count))
        let leading = Data(("--" + boundary + "\r\nContent-Disposition: form-data; name=\"request_context\"\r\nContent-Type: application/json\r\n\r\n").utf8)
        let following = Data(("\r\n--" + boundary + "\r\n").utf8)
        guard body.starts(with: leading),
              let end = body.range(of: following, options: [], in: leading.count..<body.count)?.lowerBound else {
            throw APP114BTestError.invalid("multipart context part")
        }
        return try JSONDecoder().decode(JobServiceContext.self, from: body.subdata(in: leading.count..<end))
    }
}

final class APP114BBackendResponseTests: XCTestCase {
    private static let attemptID = UUID(uuidString: "427f134d-d535-46ca-8ab8-904d14712ad5")!
    private static let jobID = UUID(uuidString: "43b2c387-537e-46f6-85e3-1db2ff2c3ccf")!
    private static let packageID = UUID(uuidString: "cc6c5fdf-026b-4af6-8280-3cb320924e7f")!
    private static let sessionID = "cc6c5fdf-026b-4af6-8280-3cb320924e7f"
    private static let manifestSHA256 = "71afec05970241de7b88cbd80fc8b2d530a4c8258ec8766bc05a71bcf6a555ef"
    private static let assetIDs = [
        UUID(uuidString: "b885819d-646f-4639-95b7-7189cc6e4a48")!,
        UUID(uuidString: "f704711b-aef8-43bc-bbc9-57a738468bb0")!
    ]
    private static let originalSHA256 = [
        "8a000e0c7b257f26891f83f56b90503a93e7666ca686ba5b61b8257d7acc2f5a",
        "0474e5db31f548843ae6f50951374fdbbf933976579e176f7007db4635481423"
    ]
    private static let framePaths = [
        "evidence/asset_b885819d-646f-4639-95b7-7189cc6e4a48/frame_00.jpg",
        "evidence/asset_f704711b-aef8-43bc-bbc9-57a738468bb0/frame_00.jpg"
    ]
    private static let responsePins: [(String, Int, String)] = [
        ("BE007R2_post_202", 669, "bd5a178edf30a555f4598407172e9433f9f7bf98c9e842740390fde57dd6b613"),
        ("BE007R2_recovery_attempt_200", 366, "89b71cadc1eff258d3e5bb37c05f990119f40135ae8965101abffa5896cb0e4c"),
        ("BE007R2_recovery_job_200", 652, "74a347ce2dd677ca0baf1c011715099b646c76babf06f8934b78163bc68eaa32"),
        ("BE007R2_result_not_ready_409", 136, "6fc8e612509a952b183a08795c7179c35e29464de330b00826f1c4cebce151d9"),
        ("BE007R2_replay_200", 668, "3e3fd4e5d3da0494ac32d57a773bf7b872afc5fb6703f11b6d1224376540422a")
    ]

    func testSelectedBackendBodiesRemainExactOriginalBytes() throws {
        for (name, count, sha256) in Self.responsePins {
            let data = try fixture(name, extension: "json")
            XCTAssertEqual(data.count, count, name)
            XCTAssertEqual(PinnedResearchSchema.digest(data), sha256, name)
            XCTAssertNotEqual(data.last, UInt8(ascii: "\n"), name)
            XCTAssertNotEqual(data.last, UInt8(ascii: "\r"), name)
        }
    }

    @MainActor
    func testConsumesBackend202ThenReopensGETOnlyWithoutSecondPost() async throws {
        let fixture = try await prepareFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let bearer = "app114b-offline-fixture-not-a-credential"
        let serviceInfo = try fixtureData("BE007ServiceInfo_valid")
        XCTAssertEqual(serviceInfo.count, 703)
        XCTAssertEqual(PinnedResearchSchema.digest(serviceInfo),
                       "ea509a4c52479704f481a7fc23e0f48aba1ad85268624b7a1ce9fcc1daf530a5")
        let transport = APP114BRecordedTransport(
            origin: fixture.authorization.authorizedOrigin, bearer: bearer,
            expectedContext: fixture.context, serviceInfo: serviceInfo,
            post202: try fixtureData("BE007R2_post_202"),
            recoveryAttempt200: try fixtureData("BE007R2_recovery_attempt_200"),
            recoveryJob200: try fixtureData("BE007R2_recovery_job_200")
        )
        let client = JobServiceClient(
            config: try ResearchServiceConfiguration(baseURL: fixture.authorization.authorizedOrigin, bearerToken: bearer),
            authorization: fixture.authorization,
            transport: .init { request, limit in try await transport.perform(request, limit: limit) }
        )

        let first = coordinator(fixture, client: client)
        let admitted = try await first.submitOnce(package: fixture.package,
            selectedIDs: fixture.selectedIDs, library: fixture.library)
        XCTAssertEqual(admitted.schemaVersion, 2)
        XCTAssertEqual(admitted.context, fixture.context)
        XCTAssertEqual(admitted.latestJob?.jobID, Self.jobID)
        XCTAssertEqual(admitted.latestJob?.revision, 1)
        XCTAssertEqual(admitted.latestJob?.state, "QUEUED")
        XCTAssertEqual(admitted.latestJob?.externalEffectState, "NOT_STARTED")
        XCTAssertNil(admitted.latestJob?.result)
        let evidenceReceipt = try await first.evidenceReceipts.load(
            manifestSHA256: fixture.context.manifestSHA256
        )
        let legacyDispatch = try await first.legacyDispatches.load(
            manifestSHA256: fixture.context.manifestSHA256
        )
        XCTAssertNotNil(evidenceReceipt)
        XCTAssertNotNil(legacyDispatch)

        let reopened = coordinator(fixture, client: client)
        let recovered = try await reopened.recoverPersisted(manifestSHA256: fixture.context.manifestSHA256)
        XCTAssertEqual(recovered.context, fixture.context)
        XCTAssertEqual(recovered.latestAttempt?.clientAttemptID, Self.attemptID)
        XCTAssertEqual(recovered.latestAttempt?.jobID, Self.jobID)
        XCTAssertEqual(recovered.latestAttempt?.admissionState, "ACCEPTED")
        XCTAssertEqual(recovered.latestJob?.jobID, Self.jobID)
        XCTAssertEqual(recovered.latestJob?.state, "QUEUED")

        do {
            _ = try await reopened.submitOnce(package: fixture.package,
                selectedIDs: fixture.selectedIDs, library: fixture.library)
            XCTFail("a persisted manifest must not submit twice")
        } catch let error as ResearchTransportError {
            XCTAssertEqual(error, .alreadySubmitted)
        }
        let snapshot = await transport.snapshot()
        XCTAssertEqual(snapshot.methods, ["GET", "POST", "GET", "GET"])
        XCTAssertEqual(snapshot.paths, [
            "/v1/service-info", "/v1/jobs",
            "/v1/attempts/427f134d-d535-46ca-8ab8-904d14712ad5",
            "/v1/jobs/43b2c387-537e-46f6-85e3-1db2ff2c3ccf"
        ])
        XCTAssertEqual(snapshot.postCount, 1)
    }

    @MainActor
    func testChangedBackend202IsNotAcceptedAndRetryStaysBlocked() async throws {
        let fixture = try await prepareFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let bearer = "app114b-mutated-fixture-not-a-credential"
        let original = try fixtureData("BE007R2_post_202")
        let text = String(decoding: original, as: UTF8.self)
        guard let range = text.range(of: "\"replayed\":false") else {
            throw APP114BTestError.invalid("replayed token")
        }
        let changed = Data(text.replacingCharacters(in: range, with: "\"replayed\":true").utf8)
        XCTAssertNotEqual(PinnedResearchSchema.digest(changed), Self.responsePins[0].2)
        let transport = APP114BRecordedTransport(
            origin: fixture.authorization.authorizedOrigin, bearer: bearer,
            expectedContext: fixture.context,
            serviceInfo: try fixtureData("BE007ServiceInfo_valid"), post202: changed,
            recoveryAttempt200: try fixtureData("BE007R2_recovery_attempt_200"),
            recoveryJob200: try fixtureData("BE007R2_recovery_job_200")
        )
        let client = JobServiceClient(
            config: try ResearchServiceConfiguration(baseURL: fixture.authorization.authorizedOrigin, bearerToken: bearer),
            authorization: fixture.authorization,
            transport: .init { request, limit in try await transport.perform(request, limit: limit) }
        )
        let first = coordinator(fixture, client: client)
        do {
            _ = try await first.submitOnce(package: fixture.package,
                selectedIDs: fixture.selectedIDs, library: fixture.library)
            XCTFail("changed Backend bytes must not be accepted")
        } catch let error as ResearchTransportError {
            XCTAssertEqual(error, .outcomeUnconfirmed)
        }
        let saved = try await first.journal.load(manifestSHA256: fixture.context.manifestSHA256)
        XCTAssertNotNil(saved)
        XCTAssertNil(saved?.latestJob)
        do {
            _ = try await first.submitOnce(package: fixture.package,
                selectedIDs: fixture.selectedIDs, library: fixture.library)
            XCTFail("an ambiguous first POST must remain blocked")
        } catch let error as ResearchTransportError {
            XCTAssertEqual(error, .alreadySubmitted)
        }
        let snapshot = await transport.snapshot()
        XCTAssertEqual(snapshot.methods, ["GET", "POST"])
        XCTAssertEqual(snapshot.postCount, 1)
    }

    @MainActor
    private func prepareFixture() async throws -> APP114BPreparedFixture {
        let request = try fixture("APP114_APP112_reference_request", extension: "multipart")
        let contentType = try fixture("APP114_APP112_reference_content_type", extension: "txt")
        XCTAssertEqual(request.count, 31_456)
        XCTAssertEqual(PinnedResearchSchema.digest(request),
                       "1c5a64f371c560651f1ca64cc02120d47a55efed25465d5c0c07ea3fdf58b47b")
        let boundary = try multipartBoundary(contentType)
        let parts = try parseMultipart(request, boundary: boundary)
        guard parts.count == 4 else { throw APP114BTestError.invalid("multipart count") }
        let manifest = parts[1].data
        guard manifest.count == 2_550, PinnedResearchSchema.digest(manifest) == Self.manifestSHA256 else {
            throw APP114BTestError.invalid("manifest bytes")
        }

        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("APP114B-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let packageDirectory = root
            .appendingPathComponent(ResearchAlgorithmRevision.r2.evidenceDirectoryName, isDirectory: true)
            .appendingPathComponent(Self.packageID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: packageDirectory, withIntermediateDirectories: true)
        try write(manifest, relativePath: "bundle.json", root: packageDirectory)
        for index in 0..<2 {
            try write(parts[index + 2].data, relativePath: Self.framePaths[index], root: packageDirectory)
        }

        let library = FileRawAssetStore(rootURL: root.appendingPathComponent("library", isDirectory: true))
        let sources = try await importSyntheticOriginals(into: library)
        var budget = ResearchEvidenceBudget()
        budget.maxAssets = 2
        budget.maxOriginalBytes = 1_024 * 1_024
        budget.maxFrames = 2
        budget.maxPayloadBytes = 29_712
        let seed = APP114BReceiptSeed(
            schemaVersion: 1, revision: .r2, packageID: Self.packageID,
            sessionID: Self.sessionID, manifestSHA256: Self.manifestSHA256,
            manifestByteCount: manifest.count, sourceSnapshots: sources, budget: budget
        )
        let receipt = try JSONDecoder().decode(ResearchEvidenceReceipt.self, from: JSONEncoder().encode(seed))
        let package = try ResearchEvidencePackage.reopen(directory: packageDirectory, receipt: receipt)
        let payload = try await package.checkedPayload(selectedIDs: Self.assetIDs, store: library)
        guard payload.totalBytes == 29_712 else { throw APP114BTestError.invalid("payload bytes") }
        let origin = URL(string: "https://app114-be007-capture.invalid")!
        let authorization = try JobServiceAuthorization(
            authorizedOrigin: origin, contractID: JobServiceValidation.contractV02,
            principalID: "be007-app112-synthetic-principal-001",
            serviceScopeID: "be007-app112-admission-scope-001",
            algorithmSourceSHA256: ResearchAlgorithmRevision.r2.sourceSHA256,
            processingProfileID: "be007_app112_synthetic_admission_v1",
            resultSchemaSHA256: ResearchAlgorithmRevision.r2.outputSHA256,
            profileMaxResultBytes: 1_048_576
        )
        let context = try JobServiceContext.make(
            authorization: authorization, clientAttemptID: Self.attemptID, payload: payload
        )
        return .init(root: root, library: library, package: package, selectedIDs: Self.assetIDs,
                     authorization: authorization, context: context)
    }

    private func coordinator(_ fixture: APP114BPreparedFixture,
                             client: JobServiceClient) -> JobRecoveryCoordinator {
        let adapter = try! X02V041ResearchAdapter(revision: .r2)
        return .init(
            client: client, journal: FileJobRecoveryStore(baseURL: fixture.root),
            legacyDispatches: FileResearchDispatchStore(baseURL: fixture.root),
            results: FileResearchAttemptStore(baseURL: fixture.root, adapter: adapter),
            adapter: adapter, expectedProvider: "alibaba_model_studio",
            expectedModel: "qwen3-vl-flash-2026-01-22",
            makeClientAttemptID: { Self.attemptID }
        )
    }

    @MainActor
    private func importSyntheticOriginals(into store: FileRawAssetStore) async throws -> [RawAsset] {
        let workspace = try await store.beginImport()
        var prepared: [PreparedRawAsset] = []
        for index in 0..<2 {
            let data = try syntheticJPEG(index)
            guard data.count == 861, PinnedResearchSchema.digest(data) == Self.originalSHA256[index] else {
                throw APP114BTestError.invalid("synthetic original")
            }
            let filename = "app114b-solid-\(index).jpg"
            try data.write(to: workspace.directory.appendingPathComponent(filename), options: .atomic)
            let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(index))
            prepared.append(.init(
                id: Self.assetIDs[index], source: .photoLibraryTest, kind: .photo,
                importedAt: date, capturedAt: date, captureTimeTrust: .photoLibraryAsset,
                captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
                sourceAssetIdentifier: nil, location: nil, localDay: LocalDay(date: date, timeZone: .gmt),
                durationSeconds: nil, pixelWidth: 20, pixelHeight: 20,
                fileSizeBytes: Int64(data.count), contentSHA256: PinnedResearchSchema.digest(data),
                selectionOrder: index, stagedFilename: filename
            ))
        }
        let result = try await store.commitImport(prepared, from: workspace)
        guard result.duplicateCount == 0, result.importedAssets.count == 2 else {
            throw APP114BTestError.invalid("synthetic ledger")
        }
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
            throw APP114BTestError.invalid("synthetic JPEG")
        }
        return data
    }

    private func fixtureData(_ name: String) throws -> Data {
        try fixture(name, extension: "json")
    }

    private func fixture(_ name: String, extension ext: String) throws -> Data {
        guard let url = Bundle(for: APP114BFixtureBundle.self).url(forResource: name, withExtension: ext) else {
            throw APP114BTestError.invalid("missing fixture " + name + "." + ext)
        }
        return try Data(contentsOf: url)
    }

    private func write(_ data: Data, relativePath: String, root: URL) throws {
        let destination = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
    }

    private func multipartBoundary(_ contentType: Data) throws -> String {
        guard let text = String(data: contentType, encoding: .ascii) else {
            throw APP114BTestError.invalid("content type")
        }
        let prefix = "multipart/form-data; boundary="
        guard text.hasPrefix(prefix) else { throw APP114BTestError.invalid("boundary") }
        return String(text.dropFirst(prefix.count))
    }

    private func parseMultipart(_ body: Data, boundary: String) throws -> [APP114BMultipartPart] {
        let delimiter = Data(("--" + boundary).utf8)
        let lineEnd = Data("\r\n".utf8)
        let headerEnd = Data("\r\n\r\n".utf8)
        let nextMarker = lineEnd + delimiter
        var cursor = 0
        var parts: [APP114BMultipartPart] = []
        while true {
            guard body[cursor...].starts(with: delimiter) else {
                throw APP114BTestError.invalid("multipart delimiter")
            }
            cursor += delimiter.count
            if body[cursor...].starts(with: Data("--\r\n".utf8)) {
                cursor += 4
                break
            }
            guard body[cursor...].starts(with: lineEnd) else {
                throw APP114BTestError.invalid("multipart line end")
            }
            cursor += lineEnd.count
            guard let headerRange = body.range(of: headerEnd, options: [], in: cursor..<body.count),
                  let header = String(data: body.subdata(in: cursor..<headerRange.lowerBound), encoding: .ascii) else {
                throw APP114BTestError.invalid("multipart header")
            }
            let lines = header.components(separatedBy: "\r\n")
            guard lines.count == 2, lines[0].hasPrefix("Content-Disposition: form-data; name=\"") else {
                throw APP114BTestError.invalid("multipart disposition")
            }
            let disposition = String(lines[0].dropFirst("Content-Disposition: form-data; name=\"".count).dropLast())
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
            guard lines[1].hasPrefix("Content-Type: ") else {
                throw APP114BTestError.invalid("multipart content type")
            }
            let payloadStart = headerRange.upperBound
            guard let marker = body.range(of: nextMarker, options: [], in: payloadStart..<body.count) else {
                throw APP114BTestError.invalid("multipart next marker")
            }
            parts.append(.init(name: name, filename: filename,
                contentType: String(lines[1].dropFirst("Content-Type: ".count)),
                data: body.subdata(in: payloadStart..<marker.lowerBound)))
            cursor = marker.lowerBound + lineEnd.count
        }
        guard cursor == body.count else { throw APP114BTestError.invalid("multipart trailing bytes") }
        return parts
    }
}
