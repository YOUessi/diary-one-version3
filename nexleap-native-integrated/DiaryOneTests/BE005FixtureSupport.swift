import Foundation
import Testing
@testable import DiaryOneInternal

private final class BE005FixtureBundle: NSObject {}

/// Exact copies of the sealed in-process BE005 export. No media or multipart
/// request bodies are bundled here, and these helpers never construct a POST.
enum BE005FixtureSupport {
    static let scenarios = ["visible", "partial_delivery", "all_copy_blocked", "partial_perception_blocked",
                            "all_perception_blocked", "empty", "highlight", "fallback", "soft_length_retained"]
    static let responseNames = ["attempt", "completed_job", "post_202", "queued_job", "replay_200", "result_not_ready", "service_info"]
    static let origin = URL(string: "https://be005-fixture.invalid")!

    static func raw(_ name: String) throws -> Data {
        let url = try #require(Bundle(for: BE005FixtureBundle.self).url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    static func object(_ name: String) throws -> ResearchJSONValue {
        try JSONDecoder().decode(ResearchJSONValue.self, from: raw(name))
    }

    static func resourceForExchangePath(_ path: String) throws -> String {
        let parts = path.split(separator: "/").map(String.init)
        guard (parts.count == 2 || parts.count == 3), scenarios.contains(parts[0]),
              let last = parts.last, last.hasSuffix(".json") else { throw ResearchAdmissionError.invalid("BE005 fixture path") }
        let stem = String(last.dropLast(5))
        if parts.count == 3 {
            guard parts[1] == "responses", responseNames.contains(stem) else { throw ResearchAdmissionError.invalid("BE005 response path") }
            return "BE005_" + parts[0] + "_responses_" + stem
        }
        guard ["bundle", "context", "exchange", "result"].contains(stem) else { throw ResearchAdmissionError.invalid("BE005 fixture kind") }
        return "BE005_" + parts[0] + "_" + stem
    }

    static func resourceForSharedPath(_ path: String) throws -> String {
        switch path {
        case "cases.json": return "V02ServiceInfo_cases"
        case "schema.json": return "V02ServiceInfo_schema"
        case "service_info.valid.json": return "V02ServiceInfo_valid"
        default:
            guard path.hasPrefix("invalid/"), path.hasSuffix(".json") else { throw ResearchAdmissionError.invalid("V02 shared fixture path") }
            let stem = String(path.dropFirst(8).dropLast(5))
            guard !stem.isEmpty, stem.utf8.allSatisfy({ (97...122).contains($0) || $0 == 95 }) else {
                throw ResearchAdmissionError.invalid("V02 negative fixture path")
            }
            return "V02ServiceInfo_invalid_" + stem
        }
    }
}

struct BE005OriginalExchange: Sendable {
    let name: String
    let exchange: ResearchJSONValue
    let profile: ResearchJSONValue
    let contextBytes: Data
    let context: JobServiceContext
    let request: ResearchRequestSnapshot
    let resultBytes: Data
    let authorization: JobServiceAuthorization
    let jobID: UUID
    let adapter: X02V041ResearchAdapter

    init(_ name: String) throws {
        guard BE005FixtureSupport.scenarios.contains(name) else { throw ResearchAdmissionError.invalid("BE005 scenario") }
        self.name = name
        exchange = try BE005FixtureSupport.object("BE005_" + name + "_exchange")
        profile = try BE005FixtureSupport.object("BE005_profile")
        contextBytes = try BE005FixtureSupport.raw("BE005_" + name + "_context")
        context = try JSONDecoder().decode(JobServiceContext.self, from: contextBytes)
        authorization = try JobServiceAuthorization(authorizedOrigin: BE005FixtureSupport.origin,
            contractID: profile.text("contract_id"), principalID: context.principalID, serviceScopeID: context.serviceScopeID,
            algorithmSourceSHA256: profile.text("algorithm_source_sha256"), processingProfileID: profile.text("processing_profile_id"),
            resultSchemaSHA256: profile.text("result_schema_sha256"), profileMaxResultBytes: profile.required("limits").integer("max_result_bytes"))
        try context.validate(authorization: authorization)
        let manifest = try BE005FixtureSupport.raw("BE005_" + name + "_bundle")
        let parsed = try JSONDecoder().decode(ResearchJSONValue.self, from: manifest)
        let ids = try Set(parsed.list("assets").map { try X02V041ResearchAdapter.assetUUID($0.text("asset_id")) })
        adapter = try X02V041ResearchAdapter(revision: .r2)
        request = try adapter.prepareRequest(manifestData: manifest, expectedRawAssetIDs: ids)
        resultBytes = try BE005FixtureSupport.raw("BE005_" + name + "_result")
        jobID = try #require(UUID(uuidString: exchange.required("completed_job").required("body").text("job_id")))
        guard context.manifestSHA256 == request.manifestSHA256,
              PinnedResearchSchema.digest(contextBytes) == (try exchange.text("request_context_sha256")),
              PinnedResearchSchema.digest(resultBytes) == (try exchange.text("result_sha256")),
              resultBytes.count == (try exchange.integer("result_byte_count")) else { throw ResearchAdmissionError.conflict }
    }

    /// Return the saved wire_file bytes, never JSON-encode exchange.body.
    func response(_ name: String) throws -> ResearchHTTPResponse {
        let record = try exchange.required(name)
        let data: Data
        if BE005FixtureSupport.responseNames.contains(name) {
            let relative = try record.text("wire_file")
            guard relative == "responses/" + name + ".json" else { throw ResearchAdmissionError.conflict }
            data = try BE005FixtureSupport.raw(BE005FixtureSupport.resourceForExchangePath(self.name + "/" + relative))
            guard data.count == (try record.integer("wire_byte_count")),
                  PinnedResearchSchema.digest(data) == (try record.text("wire_sha256")) else { throw ResearchAdmissionError.conflict }
        } else {
            guard ["result_get", "result_get_again", "result_get_after_store_reopen"].contains(name),
                  try record.required("body").text("file") == "result.json",
                  try record.required("body").integer("byte_count") == resultBytes.count,
                  try record.required("body").text("sha256") == PinnedResearchSchema.digest(resultBytes) else {
                throw ResearchAdmissionError.conflict
            }
            data = resultBytes
        }
        return try .init(status: record.integer("status"), contentType: record.required("headers").text("Content-Type"), body: data)
    }

    func client(_ transport: BE005RecordedGETTransport) throws -> JobServiceClient {
        .init(config: try ResearchServiceConfiguration(baseURL: BE005FixtureSupport.origin, bearerToken: "offline-fixture-not-a-credential"),
              authorization: authorization, transport: .init { request, limit in try await transport.perform(request, limit: limit) })
    }

    func coordinator(client: JobServiceClient, root: URL) throws -> JobRecoveryCoordinator {
        .init(client: client, journal: FileJobRecoveryStore(baseURL: root), legacyDispatches: FileResearchDispatchStore(baseURL: root),
              results: FileResearchAttemptStore(baseURL: root, adapter: adapter), adapter: adapter,
              expectedProvider: try profile.required("gateway").text("provider"), expectedModel: try profile.required("gateway").text("model"))
    }
}

struct BE005GETStep: Sendable {
    let path: String
    let response: ResearchHTTPResponse
}

/// Fail-closed in-process transport: only the exact HTTPS placeholder origin,
/// expected GET path, no body, no stream. It never delegates to URLSession.
actor BE005RecordedGETTransport {
    let steps: [BE005GETStep]
    private(set) var requests: [URLRequest] = []
    private(set) var responseLimits: [Int] = []
    init(_ steps: [BE005GETStep]) { self.steps = steps }
    func perform(_ request: URLRequest, limit: Int) throws -> ResearchHTTPResponse {
        requests.append(request); responseLimits.append(limit)
        guard requests.count <= steps.count else { throw ResearchAdmissionError.invalid("unexpected fixture request") }
        let step = steps[requests.count - 1]
        guard request.url == BE005FixtureSupport.origin.appendingPathComponent(step.path),
              request.httpMethod == "GET", request.httpBody == nil, request.httpBodyStream == nil else {
            throw ResearchAdmissionError.invalid("BE005 fixture permits only exact body-free GET")
        }
        return step.response
    }
}
