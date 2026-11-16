import Foundation
import ImageIO

/// Typed adapters for all optional public BFF capabilities. The frozen UI does
/// not gain new actions merely because an adapter is available here.
struct V4BackendServices: Sendable {
    let client: V4BFFClient

    struct Health: Decodable, Sendable {
        let status: String
        let mode: String?
        let deployment_revision: String?
        let ffmpeg_available: Bool?
        let x02: Algorithm?
        let worker: Worker?
        let upload_capacity: UploadCapacity?
        let recap_capacity: RecapCapacity?
        struct RecapCapacity: Decodable, Sendable {
            let version: String
            let max_slides: Int
        }
        struct UploadCapacity: Decodable, Sendable {
            let version: String
            let max_assets: Int
            let max_frames: Int
            let max_windows: Int
            let max_feature_bytes: Int
            let max_request_bytes: Int
            func supports(_ editor: V4ChapterEditor) -> Bool {
                version == "NATIVE_SINGLE_JOB_V2" && max_assets >= V4UploadCapacity.maxAssets &&
                max_frames >= editor.maxFrames && max_windows >= V4UploadCapacity.maxWindows &&
                max_feature_bytes >= V4UploadCapacity.maxFeatureBytes && max_request_bytes >= editor.maxRequestBytes
            }
        }
        struct Worker: Decodable, Sendable { let available: Bool; let inflight: Int?; let concurrency: Int? }
        struct Algorithm: Decodable, Sendable {
            let reachable: Bool
            let modelReady: Bool?
            let editorPolicy: String?
            let editorRevision: String?
            let previewPath: String?
            let schemaVersion: String?
            let uploadCapacity: UploadCapacity?
        }
        var editor: V4ChapterEditor? {
            guard let x02, x02.reachable, x02.modelReady == true, x02.previewPath == "/x02/v0.4.1/preview",
                  let editor = V4ChapterEditor(schema: x02.schemaVersion, policy: x02.editorPolicy),
                  x02.editorRevision == editor.revision else { return nil }
            return editor
        }
        var supportsNativeV08: Bool { editor == .product }
        var supportsNativeUploadCapacity: Bool {
            let required = editor ?? .product
            return upload_capacity?.supports(required) == true && x02?.uploadCapacity?.supports(required) == true
        }
    }
    struct Readiness: Decodable, Sendable {
        let status: String
        let checks: [String: Bool]
    }
    func health() async throws -> Health {
        try await client.json(Health.self, path: "health", authenticated: false)
    }
    func readiness() async throws -> Readiness {
        try await client.json(Readiness.self, path: "ready", authenticated: false)
    }

    /// Explicit server operation only. No UI hook and no implicit deletion on
    /// logout. V4AccountDeletionService and runtime own confirmation and cleanup.
    func deleteAccountOnServer(recoverySecret: String? = nil) async throws {
        struct Receipt: Decodable, Sendable { let deleted: Bool }
        guard client.expectedScope != nil else { throw V4IntegrationError.configuration }
        let receipt = try await client.json(Receipt.self, path: "v1/account", method: "DELETE", deletionReceipt: recoverySecret)
        guard receipt.deleted else { throw V4IntegrationError.invalidResponse }
    }

    /// Proof-only recovery after session revocation. No account deletion is sent.
    func accountDeletionConfirmed(recoverySecret: String) async throws -> Bool {
        struct Receipt: Decodable, Sendable { let deleted: Bool }
        return try await client.json(Receipt.self, path: "v1/account/deletion-status", method: "POST",
            authenticated: false, deletionReceipt: recoverySecret).deleted
    }

    enum IllustrationStyle: String, CaseIterable, Sendable { case A, B, C }
    func collage(images: [Data]) async throws -> Data {
        let parts = try Self.collageParts(images)
        let (data, _) = try await client.render(parts, path: "v1/share/collage/render", mime: "image/jpeg")
        try Self.validateJPEG(data)
        return data
    }
    func illustration(image: Data, style: IllustrationStyle, title: String) async throws -> Data {
        try Self.validateJPEG(image)
        guard title.utf8.count <= 4096 else { throw V4IntegrationError.resourceLimit }
        let parts = [Self.text("style", style.rawValue), Self.text("title", title),
            V4MultipartPart(name: "image_0", filename: "source.jpg", mime: "image/jpeg", data: image)]
        let (data, _) = try await client.render(parts, path: "v1/share/illustrated/render", mime: "image/jpeg")
        try Self.validateJPEG(data)
        return data
    }
    static func collageParts(_ images: [Data]) throws -> [V4MultipartPart] {
        guard (1...4).contains(images.count) else { throw V4IntegrationError.resourceLimit }
        for image in images { try validateJPEG(image) }
        return [text("image_count", String(images.count))] + images.enumerated().map {
            .init(name: "image_\($0.offset)", filename: "image_\($0.offset).jpg", mime: "image/jpeg", data: $0.element)
        }
    }

    struct SemanticAnalysis: Decodable, Sendable {
        let modelId: String
        let degraded: Bool
        let results: [ProbeResult]
        struct Classification: Codable, Sendable { let identifier: String; let confidence: Double }
        struct ProbeResult: Decodable, Sendable { let vector: [Double]; let classifications: [Classification] }
        func validate(count: Int) throws {
            guard !modelId.isEmpty, results.count == count else { throw V4IntegrationError.invalidResponse }
            for row in results {
                guard row.vector.count == 512, row.vector.allSatisfy(\.isFinite),
                      row.vector.contains(where: { $0 != 0 }), row.classifications.count <= 32,
                      row.classifications.allSatisfy({ !$0.identifier.isEmpty && $0.confidence.isFinite && (0...1).contains($0.confidence) }) else {
                    throw V4IntegrationError.invalidResponse
                }
            }
        }
    }
    /// Diagnostic/optional remote analysis. Never silently substitute these
    /// vectors for the pinned on-device model space in a Chapter evidence bundle.
    func analyze(jpegs: [Data]) async throws -> SemanticAnalysis {
        guard (1...16).contains(jpegs.count), jpegs.reduce(0, { $0 + $1.count }) <= 32 * 1_024 * 1_024 else {
            throw V4IntegrationError.resourceLimit
        }
        for jpeg in jpegs {
            guard jpeg.count <= 8 * 1_024 * 1_024 else { throw V4IntegrationError.resourceLimit }
            try Self.validateJPEG(jpeg)
        }
        let parts = jpegs.enumerated().map { V4MultipartPart(name: "probe_\($0.offset)",
            filename: "probe_\($0.offset).jpg", mime: "image/jpeg", data: $0.element) }
        let result = try await client.analyzeProbes(SemanticAnalysis.self, parts: parts)
        try result.validate(count: jpegs.count)
        return result
    }

    struct SemanticRoute: Encodable, Sendable {
        let duration_ms: Int
        let profile_id: String
        let model_id: String
        let analyzer_degraded: Bool
        let probes: [Probe]
        struct Probe: Encodable, Sendable {
            let requested_ms: Int
            let actual_pts_ms: Int
            let vector: [Double]
            let classifications: [SemanticAnalysis.Classification]
        }
        func validate() throws {
            guard duration_ms > 0, !model_id.isEmpty, !profile_id.isEmpty, (1...128).contains(probes.count) else {
                throw V4IntegrationError.invalidResponse
            }
            for probe in probes {
                guard probe.requested_ms >= 0, probe.actual_pts_ms >= 0,
                      (1...4096).contains(probe.vector.count), probe.vector.allSatisfy(\.isFinite),
                      probe.classifications.count <= 32,
                      probe.classifications.allSatisfy({ !$0.identifier.isEmpty && $0.identifier.count <= 128 &&
                        $0.confidence.isFinite && (0...1).contains($0.confidence) }) else {
                    throw V4IntegrationError.invalidResponse
                }
            }
        }
    }
    struct RouteAudit: Decodable, Sendable {
        let ok: Bool
        let probe_count: Int
        let model_id: String
        let analyzer_degraded: Bool
    }
    /// The backend returns an audit echo, not authoritative frame selections.
    func auditRoute(_ route: SemanticRoute) async throws -> RouteAudit {
        try route.validate()
        let result = try await client.json(RouteAudit.self, path: "v1/evidence/semantic-route", method: "POST",
            body: JSONEncoder().encode(route))
        guard result.ok, result.probe_count == route.probes.count, result.model_id == route.model_id,
              result.analyzer_degraded == route.analyzer_degraded else { throw V4IntegrationError.invalidResponse }
        return result
    }

    private static func text(_ name: String, _ value: String) -> V4MultipartPart {
        .init(name: name, filename: nil, mime: "text/plain", data: Data(value.utf8))
    }
    static func validateJPEG(_ data: Data) throws {
        guard !data.isEmpty, data.count <= 10 * 1_024 * 1_024 else { throw V4IntegrationError.resourceLimit }
        guard data.prefix(2) == Data([0xff, 0xd8]),
              let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 24_000_000 / height,
              CGImageSourceCreateImageAtIndex(source, 0, nil) != nil else { throw V4IntegrationError.invalidResponse }
    }
}
