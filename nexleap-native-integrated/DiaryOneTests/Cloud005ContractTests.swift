import Foundation
import Testing
@testable import DiaryOneInternal

private final class Cloud005FixtureBundle: NSObject {}

/// Original producer bytes, never synthesized from the App identity under test.
enum Cloud005Fixture {
    private struct Inventory: Decodable {
        struct Entry: Decodable { let name: String; let bytes: Int; let sha256: String }
        let files: [Entry]
    }

    static func data(_ suffix: String) throws -> Data {
        let inventory = try resource("Cloud005_manifest")
        guard PinnedResearchSchema.digest(inventory) == "05f2b8188fe599c53a04a1dc54478ca9b3bd59a188c7c8c6866466817bfa5d01" else {
            throw ResearchAdmissionError.invalid("Cloud005 fixture inventory changed")
        }
        let entries = try JSONDecoder().decode(Inventory.self, from: inventory).files
        let name = "Cloud005_" + suffix
        let entry = try #require(entries.first { $0.name == name + ".json" })
        let bytes = try resource(name)
        guard bytes.count == entry.bytes, PinnedResearchSchema.digest(bytes) == entry.sha256 else {
            throw ResearchAdmissionError.invalid("Cloud005 original response bytes changed")
        }
        return bytes
    }

    private static func resource(_ name: String) throws -> Data {
        try Data(contentsOf: #require(Bundle(for: Cloud005FixtureBundle.self).url(forResource: name, withExtension: "json")))
    }
}

private actor Cloud005Transport {
    let body: Data
    private(set) var requests: [URLRequest] = []
    init(_ suffix: String = "service_info") throws { body = try Cloud005Fixture.data(suffix) }

    func perform(_ request: URLRequest, limit: Int) throws -> ResearchHTTPResponse {
        requests.append(request)
        guard request.url?.absoluteString == "https://cloud005-contract.invalid/v1/service-info",
              request.httpMethod == "GET", request.httpBody == nil, limit == 65_536 else {
            throw JobServiceError.invalidWire
        }
        return .init(status: 200, contentType: "application/json", body: body)
    }
}

struct Cloud005ContractTests {
    private let origin = URL(string: "https://cloud005-contract.invalid")!

    @Test func shippingIdentityMatchesIndependentCloudConstants() throws {
        let cloud = try #require(JSONSerialization.jsonObject(with: Cloud005Fixture.data("identity")) as? [String: Any])
        let app = InternalCloudJobIdentity.r2V163Staging
        #expect(cloud["CONTRACT_ID"] as? String == app.contractID)
        #expect(cloud["PRINCIPAL_ID"] as? String == app.principalID)
        #expect(cloud["SERVICE_SCOPE_ID"] as? String == app.serviceScopeID)
        #expect(cloud["PROCESSING_PROFILE_ID"] as? String == app.processingProfileID)
        #expect(cloud["ALGORITHM_SOURCE_SHA256"] as? String == app.algorithmSourceSHA256)
        #expect(cloud["RESULT_SCHEMA_SHA256"] as? String == app.resultSchemaSHA256)
        #expect(cloud["MAX_RESULT_BYTES"] as? Int == app.profileMaxResultBytes)
        #expect(cloud["PROVIDER"] as? String == app.expectedProvider)
        #expect(cloud["MODEL"] as? String == app.expectedModel)
        #expect(cloud["DEPLOYMENT_ID"] as? String == "diary-one-staging-r2-v163-005")
        #expect(cloud["QWEN_COMPATIBILITY_PROFILE_ID"] as? String == "qwen3_vl_snapshot_prompt_json_v1")
    }

    @Test func shippingPreflightConsumesOriginalCloudServiceResponse() async throws {
        let wire = try Cloud005Transport()
        _ = try await client(wire).preflight()
        let requests = await wire.requests
        #expect(requests.count == 1)
        #expect(requests.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
    }

    @Test(arguments: ["r2_v163_qwen3_vl_flash_20260122_v1", "unapproved_future_profile"])
    func wrongProfileFailsClosedWithoutPOST(_ profile: String) async throws {
        let wire = try Cloud005Transport()
        await #expect(throws: JobServiceError.identityMismatch) {
            try await client(wire, identity: identity(profile: profile)).preflight()
        }
        #expect(await wire.requests.count == 1)
    }

    @Test func occupied005DoesNotAuthorizeAnotherSubmission() async throws {
        let wire = try Cloud005Transport("service_info_occupied")
        await #expect(throws: JobServiceError.notAccepting) { try await client(wire).preflight() }
        #expect(await wire.requests.count == 1)
    }

    @Test func newDefaultNeverMigratesOrReplaysAnOldPersistedAttempt() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Cloud005LegacyClaim-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let old = try identity(profile: "r2_v163_qwen3_vl_flash_20260122_v1").authorization(origin: origin)
        let hash = String(repeating: "1", count: 64)
        let context = JobServiceContext(
            contractID: old.contractID, principalID: old.principalID, serviceScopeID: old.serviceScopeID,
            clientAttemptID: UUID(), algorithmSourceSHA256: old.algorithmSourceSHA256,
            processingProfileID: old.processingProfileID, manifestSHA256: hash,
            parts: [.init(relativePath: "bundle.json", sha256: hash, byteCount: 10)]
        )
        let journal = FileJobRecoveryStore(baseURL: root)
        let original = try await journal.claim(authorization: old, context: context)
        let wire = try Cloud005Transport()
        let pipeline = try InternalCloudJobPipeline(
            baseURL: root,
            rawAssetStore: FileRawAssetStore(rootURL: root.appendingPathComponent("raw")),
            diaryArchive: FileDiaryArchive(rootURL: root.appendingPathComponent("diary")),
            profile: InternalCloudConnectionProfile(endpoint: origin, bearerToken: "synthetic-only",
                                                    certificateSHA256: String(repeating: "0", count: 64)),
            identity: .r2V163Staging,
            transport: .init { try await wire.perform($0, limit: $1) }
        )
        await #expect(throws: ResearchAdmissionError.conflict) { try await pipeline.reconcile(manifestSHA256: hash) }
        #expect(try await journal.load(manifestSHA256: hash) == original)
        #expect(await wire.requests.isEmpty)
    }

    private func client(_ wire: Cloud005Transport, identity: InternalCloudJobIdentity = .r2V163Staging) throws -> JobServiceClient {
        try .init(config: .init(baseURL: origin, bearerToken: "synthetic-only"),
                  authorization: identity.authorization(origin: origin),
                  transport: .init { try await wire.perform($0, limit: $1) })
    }

    private func identity(profile: String) -> InternalCloudJobIdentity {
        let current = InternalCloudJobIdentity.r2V163Staging
        return .init(contractID: current.contractID, principalID: current.principalID,
                     serviceScopeID: current.serviceScopeID, processingProfileID: profile,
                     algorithmSourceSHA256: current.algorithmSourceSHA256,
                     resultSchemaSHA256: current.resultSchemaSHA256,
                     profileMaxResultBytes: current.profileMaxResultBytes,
                     expectedProvider: current.expectedProvider, expectedModel: current.expectedModel)
    }
}
