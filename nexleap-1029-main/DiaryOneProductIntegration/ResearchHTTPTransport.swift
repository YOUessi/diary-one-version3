import CryptoKit
import Foundation
import Security

enum ResearchTransportError: Error, Equatable {
    case configuration, healthContract, responseSize, responseType, redirect
    case certificatePin
    case http(Int), alreadySubmitted, outcomeUnconfirmed, responseRejected, localPersistenceUnconfirmed
}

/// Exact leaf-certificate identity for the Internal staging transport. The pin
/// is configuration, not a credential, but it is kept out of product defaults.
struct ResearchCertificatePin: Equatable, Sendable {
    let sha256: Data

    var hexSHA256: String {
        sha256.map { String(format: "%02x", $0) }.joined()
    }

    init(hexSHA256: String) throws {
        let normalized = hexSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.utf8.count == 64,
              normalized.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw ResearchTransportError.certificatePin
        }
        var bytes = [UInt8]()
        bytes.reserveCapacity(32)
        var index = normalized.startIndex
        for _ in 0..<32 {
            let next = normalized.index(index, offsetBy: 2)
            guard let byte = UInt8(normalized[index..<next], radix: 16) else {
                throw ResearchTransportError.certificatePin
            }
            bytes.append(byte)
            index = next
        }
        sha256 = Data(bytes)
    }

    func matches(leafCertificateDER: Data) -> Bool {
        let actual = Data(SHA256.hash(data: leafCertificateDER))
        guard actual.count == sha256.count else { return false }
        return zip(actual, sha256).reduce(UInt8(0)) { partial, bytes in
            partial | (bytes.0 ^ bytes.1)
        } == 0
    }
}

/// Explicit, memory-only configuration. No default endpoint or persistent credential.
struct ResearchServiceConfiguration: Sendable {
    let baseURL: URL
    private let bearerToken: String

    init(baseURL: URL, bearerToken: String) throws {
        guard let parts = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              parts.scheme == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.percentEncodedPath.isEmpty || parts.percentEncodedPath == "/",
              parts.port == nil || (1...65535).contains(parts.port!),
              !bearerToken.isEmpty, bearerToken.count <= 4096,
              bearerToken.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw ResearchTransportError.configuration
        }
        self.baseURL = baseURL.appendingPathComponent("")
        self.bearerToken = bearerToken
    }

    func request(path: String, method: String) -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = method == "GET" ? 15 : 900
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + bearerToken, forHTTPHeaderField: "Authorization")
        return request
    }
}

struct ResearchHTTPResponse: Sendable {
    let status: Int
    let contentType: String?
    let body: Data

    func jsonBody(limit: Int) throws -> Data {
        guard body.count <= limit else { throw ResearchTransportError.responseSize }
        guard status == 200 else { throw ResearchTransportError.http(status) }
        guard contentType?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased() == "application/json" else {
            throw ResearchTransportError.responseType
        }
        return body
    }
}

/// Injectable for deterministic tests. Live transport is never constructed by an App factory in APP083.
struct ResearchHTTPTransport: Sendable {
    let perform: @Sendable (URLRequest, Int) async throws -> ResearchHTTPResponse

    static let urlSession = ResearchHTTPTransport { request, limit in
        try Task.checkCancellation()
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.waitsForConnectivity = false
        config.timeoutIntervalForResource = 900
        let session = URLSession(configuration: config, delegate: ResearchNoRedirectDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == request.url else {
            throw ResearchTransportError.redirect
        }
        guard response.expectedContentLength <= Int64(limit) else { throw ResearchTransportError.responseSize }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < limit else { throw ResearchTransportError.responseSize }
            data.append(byte)
        }
        return .init(status: http.statusCode, contentType: http.value(forHTTPHeaderField: "Content-Type"), body: data)
    }

    /// Internal staging only. A self-signed certificate is accepted solely
    /// when its leaf DER digest and destination host match the configured pin.
    /// No pin fallback or default-trust retry is attempted.
    static func pinnedURLSession(pin: ResearchCertificatePin, host: String) throws -> Self {
        let normalizedHost = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedHost.isEmpty, normalizedHost.utf8.count <= 253,
              normalizedHost.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw ResearchTransportError.configuration
        }
        return ResearchHTTPTransport { request, limit in
            try Task.checkCancellation()
            guard request.url?.host?.lowercased() == normalizedHost else {
                throw ResearchTransportError.certificatePin
            }
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.urlCredentialStorage = nil
            config.waitsForConnectivity = false
            config.timeoutIntervalForResource = 900
            let delegate = ResearchPinnedCertificateDelegate(host: normalizedHost, pin: pin)
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.url == request.url else {
                throw ResearchTransportError.redirect
            }
            guard response.expectedContentLength <= Int64(limit) else {
                throw ResearchTransportError.responseSize
            }
            var data = Data()
            for try await byte in bytes {
                try Task.checkCancellation()
                guard data.count < limit else { throw ResearchTransportError.responseSize }
                data.append(byte)
            }
            return .init(status: http.statusCode,
                         contentType: http.value(forHTTPHeaderField: "Content-Type"), body: data)
        }
    }
}

/// No credential-bearing redirect, HTTP authentication retry or user certificate bypass.
final class ResearchNoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
                          ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}

/// Deliberately separate from the default-trust delegate so a failed pin can
/// never fall through to another authentication path.
final class ResearchPinnedCertificateDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let host: String
    private let pin: ResearchCertificatePin

    init(host: String, pin: ResearchCertificatePin) {
        self.host = host
        self.pin = pin
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              challenge.protectionSpace.host.lowercased() == host,
              let trust = challenge.protectionSpace.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first,
              pin.matches(leafCertificateDER: SecCertificateCopyData(leaf) as Data) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

struct ResearchServiceHealth: Sendable {
    let provider: String
    let model: String
    let maximumAssets: Int

    /// Contract compatibility only: /health does not attest source/build identity or authorize paid use.
    static func admit(_ response: ResearchHTTPResponse) throws -> Self {
        let json = try JSONDecoder().decode(ResearchJSONValue.self, from: response.jsonBody(limit: 64 * 1024))
        // Historical R1 only. R2 still advertises the legacy V03 field, so that
        // field alone must not route a newer algorithm through the R1 sender.
        guard json["runtimePolicies"] == nil else { throw ResearchTransportError.healthContract }
        let strings = [
            "status": "ok", "schemaVersion": "DIARY_ONE_X02_STAGED_PREVIEW_V04_1",
            "pipelineVersion": "X02_STAGED_REAL_MEDIA_PREVIEW_V04_1",
            "appLibraryBundleVersion": "DIARY_ONE_APP_LIBRARY_BUNDLE_V03",
            "previewPath": "/x02/v0.4.1/preview", "runSidecarPath": "/x02/v0.4.1/run-sidecar",
            "storylineContractVersion": "DIARY_ONE_X02_STORYLINE_V03",
            "storylineContractSHA256": "21b3d7e404bc0209cd99d062ecc493e769d13517603bae913c19eb7474d99cca",
            "observationSemanticContractVersion": "DIARY_ONE_X02_OBSERVATION_COMPATIBILITY_V02",
            "observationSemanticContractSHA256": "75f898d7b6fccbe1d3f831f97f772c27eeb74dd474b031c5fa660f782079635e",
            "fieldDegradationContractVersion": "DIARY_ONE_X02_FIELD_DEGRADATION_V01",
            "fieldDegradationContractSHA256": "310156a23edb7f5e8d898862824f30b68376c2c5fdb0d24ad6b857666ef63117",
            "writerSurfacePolicyVersion": "DIARY_ONE_X02_WRITER_SURFACE_V02",
            "chapterMediaPolicyVersion": "DIARY_ONE_X02_CHAPTER_MEDIA_V01",
            "phoneTestEvidenceProfileVersion": "PHONE_TEST_DURATION_WINDOWS_V01",
            "evaluationRunMode": "FRESH_FULL_RUN", "executionMode": "X02_STAGED_REAL_MEDIA_PREVIEW_NOT_PRODUCTION"
        ]
        for (key, expected) in strings where json[key] != .string(expected) { throw ResearchTransportError.healthContract }
        let flags = ["modelReady": true, "experimental": true, "productionReady": false,
                     "leaderboardEligible": false, "crossRunSemanticCacheUsed": false,
                     "fullStagedPipelineImplemented": false, "s13Executed": false,
                     "runAuditEnabled": true, "failedRunAuditEnabled": true,
                     "durationAwarePhoneTestEvidence": true, "fieldLevelObservationDegradation": true]
        for (key, expected) in flags where json[key] != .bool(expected) { throw ResearchTransportError.healthContract }
        for (key, expected) in ["perceptionBatchMaxAssets": 3, "perceptionBatchMaxFrames": 18,
                               "perceptionBatchMaxEvidenceBytes": 4_194_304, "perceptionSingleAssetRetryLimit": 1] {
            guard try json.integer(key) == expected else { throw ResearchTransportError.healthContract }
        }
        let provider = try json.text("provider"), model = try json.text("model"), maximum = try json.integer("maxAssets")
        guard !provider.isEmpty, !model.isEmpty, maximum > 0, maximum <= 10_000 else { throw ResearchTransportError.healthContract }
        return .init(provider: provider, model: model, maximumAssets: maximum)
    }
}

struct ResearchMultipartBody: Sendable {
    let data: Data
    let contentType: String

    static func encode(_ payload: ResearchEvidencePayload, maximumBytes: Int = 66 * 1024 * 1024,
                       boundary: String = "DiaryOne-" + UUID().uuidString) throws -> Self {
        guard maximumBytes > 0, maximumBytes <= 258 * 1024 * 1024,
              !boundary.isEmpty, boundary.count <= 70,
              boundary.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }) else {
            throw ResearchAdmissionError.invalid("multipart boundary/budget")
        }
        let json = try JSONDecoder().decode(ResearchJSONValue.self, from: payload.request.manifestData)
        let frames = try json.list("assets").flatMap { try $0.list("frames") }
        guard payload.parts.count == frames.count + 1,
              payload.parts.first?.relativePath == "bundle.json",
              payload.parts.first?.data == payload.request.manifestData else { throw ResearchAdmissionError.invalid("multipart inventory") }
        var body = Data()
        func append(_ bytes: Data) throws {
            guard bytes.count <= maximumBytes - body.count else { throw ResearchTransportError.responseSize }
            body.append(bytes)
        }
        for (index, part) in payload.parts.enumerated() {
            try Task.checkCancellation()
            let name = index == 0 ? "manifest" : try frames[index - 1].text("frame_id")
            if index > 0 {
                guard part.relativePath == (try frames[index - 1].text("relative_path")) else { throw ResearchAdmissionError.invalid("frame order") }
            }
            // Path never enters a header. Safe frame ID is both the field and generated filename.
            guard name.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
                  part.data.range(of: Data(boundary.utf8)) == nil else { throw ResearchAdmissionError.invalid("multipart field/boundary collision") }
            let filename = index == 0 ? "bundle.json" : name + ".jpg"
            let type = index == 0 ? "application/json" : "image/jpeg"
            try append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\nContent-Type: \(type)\r\n\r\n".utf8))
            try append(part.data)
            try append(Data("\r\n".utf8))
        }
        try append(Data("--\(boundary)--\r\n".utf8))
        return .init(data: body, contentType: "multipart/form-data; boundary=" + boundary)
    }
}
