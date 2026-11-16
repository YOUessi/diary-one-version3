import Foundation

/// Obtained only after an authenticated, no-media preflight on an explicitly authorized origin.
/// It does not replace the coordinator's durable context/claim or the Owner's current media consent.
struct JobServicePreflight: Sendable {
    fileprivate let authorization: JobServiceAuthorization
    fileprivate let origin: URL
    fileprivate let limits: JobServiceLimits
    fileprivate init(authorization: JobServiceAuthorization, origin: URL, limits: JobServiceLimits) {
        self.authorization = authorization; self.origin = origin; self.limits = limits
    }
}

fileprivate struct JobServiceLimits: Decodable, Sendable {
    let maxRequestBytes: Int
    let maxRequestContextBytes: Int
    let maxManifestBytes: Int
    let maxResultBytes: Int
    let maxAssets: Int
    let maxFrames: Int
    let maxQueuedJobs: Int
    let maxInputBytes: Int?
    let maxActiveAttempts: Int?
    enum CodingKeys: String, CodingKey {
        case maxRequestBytes = "max_request_bytes", maxRequestContextBytes = "max_request_context_bytes"
        case maxManifestBytes = "max_manifest_bytes", maxResultBytes = "max_result_bytes"
        case maxAssets = "max_assets", maxFrames = "max_frames", maxQueuedJobs = "max_queued_jobs"
        case maxInputBytes = "max_input_bytes", maxActiveAttempts = "max_active_attempts"
    }
    func validate(contractID: String) throws {
        let common = [maxRequestBytes, maxRequestContextBytes, maxManifestBytes, maxResultBytes,
                      maxAssets, maxFrames, maxQueuedJobs]
        guard common.allSatisfy({ $0 > 0 }) else { throw JobServiceError.invalidWire }
        if contractID == JobServiceValidation.contractV02 {
            guard let maxInputBytes, let maxActiveAttempts,
                  (common + [maxInputBytes, maxActiveAttempts]).allSatisfy({ (1...Int(Int32.max)).contains($0) }),
                  maxManifestBytes <= maxInputBytes, maxInputBytes <= maxRequestBytes,
                  maxRequestContextBytes <= maxRequestBytes, maxQueuedJobs <= maxActiveAttempts else {
                throw JobServiceError.invalidWire
            }
        } else {
            guard contractID == JobServiceValidation.contractV01,
                  maxInputBytes == nil, maxActiveAttempts == nil else { throw JobServiceError.invalidWire }
        }
    }
}

/// APP097 offline composition only: deliberately requires an injected transport, with no live default.
/// Each method sends at most one request; errors never cause retry, identity migration or a fresh ID.
struct JobServiceClient: Sendable {
    let config: ResearchServiceConfiguration
    let authorization: JobServiceAuthorization
    let transport: ResearchHTTPTransport

    func preflight() async throws -> JobServicePreflight {
        let request = try request(path: "v1/service-info", method: "GET")
        let response = try await transport.perform(request, Self.wireLimit)
        let data = try responseData(response, statuses: [200], limit: Self.wireLimit, context: nil)
        let object = try JobServiceStrictJSON.object(data, required: ["contract_id", "principal_id", "service_scope_id",
            "deployment_id", "algorithm_source_sha256", "accepted_profile_ids", "accepting_jobs", "limits"])
        guard object["contract_id"] as? String == authorization.contractID,
              object["principal_id"] as? String == authorization.principalID,
              object["service_scope_id"] as? String == authorization.serviceScopeID,
              object["algorithm_source_sha256"] as? String == authorization.algorithmSourceSHA256,
              let profiles = object["accepted_profile_ids"] as? [String], !profiles.isEmpty,
              Set(profiles).count == profiles.count, profiles.contains(authorization.processingProfileID) else {
            throw JobServiceError.identityMismatch
        }
        for profile in profiles { try JobServiceValidation.identity(profile, contractID: authorization.contractID) }
        guard let deployment = object["deployment_id"] as? String else { throw JobServiceError.invalidWire }
        try JobServiceValidation.identity(deployment, contractID: authorization.contractID)
        struct Info: Decodable { let accepting_jobs: Bool; let limits: JobServiceLimits }
        let info = try JSONDecoder().decode(Info.self, from: data)
        let commonKeys = ["max_request_bytes", "max_request_context_bytes", "max_manifest_bytes",
            "max_result_bytes", "max_assets", "max_frames", "max_queued_jobs"]
        let v02 = authorization.contractID == JobServiceValidation.contractV02
        try JobServiceStrictJSON.keys(object["limits"], required: commonKeys + (v02 ? ["max_input_bytes", "max_active_attempts"] : []))
        try info.limits.validate(contractID: authorization.contractID)
        if v02 {
            // A changed service configuration cannot enlarge the already-bound
            // execution profile's saved-result allowance, even after reopening.
            guard info.limits.maxResultBytes == authorization.profileMaxResultBytes else {
                throw JobServiceError.identityMismatch
            }
        }
        guard info.accepting_jobs else { throw JobServiceError.notAccepting }
        return .init(authorization: authorization, origin: try JobServiceValidation.origin(config.baseURL), limits: info.limits)
    }

    func submit(checkedPayload payload: ResearchEvidencePayload, context: JobServiceContext,
                preflight: JobServicePreflight) async throws -> JobServiceJob {
        // Origin and identity validation precede even constructing the multipart/body with private bytes.
        var request = try request(path: "v1/jobs", method: "POST", context: context)
        guard preflight.authorization == authorization,
              preflight.origin == (try JobServiceValidation.origin(config.baseURL)) else { throw JobServiceError.preflightMismatch }
        try context.validate(authorization: authorization)
        let expected = try JobServiceContext.make(authorization: authorization, clientAttemptID: context.clientAttemptID, payload: payload)
        guard expected.parts == context.parts, expected.manifestSHA256 == context.manifestSHA256,
              PinnedResearchSchema.digest(payload.request.manifestData) == context.manifestSHA256 else { throw JobServiceError.invalidPayload }
        let manifest = try JSONDecoder().decode(ResearchJSONValue.self, from: payload.request.manifestData)
        let assets = try manifest.list("assets"), frames = try assets.flatMap { try $0.list("frames") }
        guard assets.count <= min(preflight.limits.maxAssets, 200), frames.count <= min(preflight.limits.maxFrames, 1_200),
              payload.request.manifestData.count <= min(preflight.limits.maxManifestBytes, 2 * 1_024 * 1_024) else {
            throw JobServiceError.invalidPayload
        }
        if let inputLimit = preflight.limits.maxInputBytes {
            // Exact selected manifest + JPEG bytes, excluding context and MIME
            // framing. This is deliberately independent of max_request_bytes.
            guard payload.totalBytes <= min(inputLimit, 66 * 1_024 * 1_024) else { throw JobServiceError.invalidPayload }
        }
        try Self.validateFrameNames(in: payload.request.manifestData)
        let contextData = try Self.encode(context)
        guard contextData.count <= min(preflight.limits.maxRequestContextBytes, Self.wireLimit) else { throw JobServiceError.invalidPayload }
        let boundary = "DiaryOneJobs-" + UUID().uuidString
        // Reuse the existing exact-byte serializer. The context prefix consumes the same total budget.
        let prefix = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"request_context\"\r\nContent-Type: application/json\r\n\r\n".utf8)
            + contextData + Data("\r\n".utf8)
        let maximum = min(preflight.limits.maxRequestBytes, 66 * 1_024 * 1_024)
        guard prefix.count < maximum, contextData.range(of: Data(boundary.utf8)) == nil else { throw JobServiceError.invalidPayload }
        let multipart = try ResearchMultipartBody.encode(payload, maximumBytes: maximum - prefix.count, boundary: boundary)
        let body = prefix + multipart.data
        guard body.count <= maximum else { throw JobServiceError.invalidPayload }
        request.httpBody = body
        request.setValue(multipart.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(String(body.count), forHTTPHeaderField: "Content-Length")
        try Task.checkCancellation()
        let response = try await transport.perform(request, Self.wireLimit)
        let data = try responseData(response, statuses: [200, 202], limit: Self.wireLimit, context: context)
        let object = try JobServiceStrictJSON.object(data, required: Self.jobKeys + ["replayed"])
        struct Replay: Decodable { let replayed: Bool }
        let replay = try JSONDecoder().decode(Replay.self, from: data)
        guard replay.replayed == (response.status == 200) else { throw JobServiceError.invalidWire }
        let job = try decodeJob(data, object: object, context: context)
        if authorization.contractID == JobServiceValidation.contractV02, response.status == 202 {
            // A fresh admission response is narrower than the general Job DTO.
            // Later or cancellation-bearing states are recovered only from the
            // original bound resource; they cannot masquerade as a new enqueue.
            guard job.revision == 1, job.state == "QUEUED", job.externalEffectState == "NOT_STARTED",
                  job.result == nil, !job.cancelRequested, job.cancelEffect == "NONE", job.errorCode == nil else {
                throw JobServiceError.invalidWire
            }
        }
        return job
    }

    func queryAttempt(context: JobServiceContext) async throws -> JobServiceAttempt {
        let request = try request(path: "v1/attempts/" + context.clientAttemptID.uuidString.lowercased(), method: "GET", context: context)
        let response = try await transport.perform(request, Self.wireLimit)
        return try decodeAttempt(responseData(response, statuses: [200], limit: Self.wireLimit, context: context), context: context)
    }

    func queryJob(id: UUID, context: JobServiceContext) async throws -> JobServiceJob {
        let request = try request(path: "v1/jobs/" + id.uuidString.lowercased(), method: "GET", context: context)
        let response = try await transport.perform(request, Self.wireLimit)
        let data = try responseData(response, statuses: [200], limit: Self.wireLimit, context: context, jobID: id)
        let object = try JobServiceStrictJSON.object(data, required: Self.jobKeys)
        let job = try decodeJob(data, object: object, context: context)
        guard job.jobID == id else { throw JobServiceError.identityMismatch }
        return job
    }

    func result(job: JobServiceJob, context: JobServiceContext) async throws -> Data {
        try job.validate(context: context, authorization: authorization)
        guard job.state == "COMPLETED", let descriptor = job.result else { throw JobServiceError.invalidWire }
        let request = try request(path: "v1/jobs/" + job.jobID.uuidString.lowercased() + "/result", method: "GET", context: context)
        let response = try await transport.perform(request, descriptor.byteCount)
        let data = try responseData(response, statuses: [200], limit: descriptor.byteCount, context: context, jobID: job.jobID)
        guard data.count == descriptor.byteCount, PinnedResearchSchema.digest(data) == descriptor.sha256,
              let parsed = try? JSONSerialization.jsonObject(with: data), parsed is [String: Any] else { throw JobServiceError.resultIntegrity }
        // The coordinator additionally admits exact R1 content and provider/model before durable publication.
        return data
    }

    func cancel(context: JobServiceContext) async throws -> JobServiceAttempt {
        var request = try request(path: "v1/attempts/" + context.clientAttemptID.uuidString.lowercased() + "/cancel", method: "POST", context: context)
        request.httpBody = try Self.encode(["contract_id": context.contractID, "principal_id": context.principalID,
                                           "service_scope_id": context.serviceScopeID])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let response = try await transport.perform(request, Self.wireLimit)
        let attempt = try decodeAttempt(responseData(response, statuses: [200], limit: Self.wireLimit, context: context), context: context)
        guard attempt.cancelRequested else { throw JobServiceError.invalidWire }
        return attempt
    }

    private func request(path: String, method: String, context: JobServiceContext? = nil) throws -> URLRequest {
        try Task.checkCancellation()
        try authorization.validate()
        guard try JobServiceValidation.origin(config.baseURL) == JobServiceValidation.origin(authorization.authorizedOrigin) else {
            throw JobServiceError.unauthorizedOrigin
        }
        if let context { try context.validate(authorization: authorization) }
        var request = config.request(path: path, method: method)
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        if let context {
            request.setValue(context.principalID, forHTTPHeaderField: "X-Diary-Expected-Principal")
            request.setValue(context.serviceScopeID, forHTTPHeaderField: "X-Diary-Expected-Scope")
        }
        return request
    }

    private func decodeAttempt(_ data: Data, context: JobServiceContext) throws -> JobServiceAttempt {
        let object = try JobServiceStrictJSON.object(data, required: ["contract_id", "principal_id", "service_scope_id",
            "client_attempt_id", "revision", "admission_state", "job_id", "cancel_requested", "cancel_effect", "error_code"])
        try JobServiceStrictJSON.uuid(object["client_attempt_id"])
        if !(object["job_id"] is NSNull) { try JobServiceStrictJSON.uuid(object["job_id"]) }
        let attempt = try JSONDecoder().decode(JobServiceAttempt.self, from: data)
        try attempt.validate(context: context, authorization: authorization)
        return attempt
    }

    private func decodeJob(_ data: Data, object: [String: Any], context: JobServiceContext) throws -> JobServiceJob {
        try JobServiceStrictJSON.uuid(object["client_attempt_id"]); try JobServiceStrictJSON.uuid(object["job_id"])
        if !(object["result"] is NSNull) {
            try JobServiceStrictJSON.keys(object["result"], required: ["sha256", "byte_count", "schema_sha256"])
        }
        let job = try JSONDecoder().decode(JobServiceJob.self, from: data)
        try job.validate(context: context, authorization: authorization)
        return job
    }

    private func responseData(_ response: ResearchHTTPResponse, statuses: Set<Int>, limit: Int,
                              context: JobServiceContext?, jobID: UUID? = nil) throws -> Data {
        guard response.body.count <= limit else { throw JobServiceError.responseSize }
        guard response.contentType?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased() == "application/json" else {
            throw JobServiceError.responseType
        }
        guard statuses.contains(response.status) else {
            if (300...399).contains(response.status) { throw JobServiceError.http(response.status) }
            let object = try JobServiceStrictJSON.object(response.body, required: ["contract_id", "code", "client_action", "job_id", "client_attempt_id"])
            guard object["contract_id"] as? String == authorization.contractID,
                  let code = object["code"] as? String, let action = object["client_action"] as? String,
                  ["STOP", "QUERY_ATTEMPT", "QUERY_JOB", "REAUTHENTICATE", "WAIT_FOR_RECONCILIATION"].contains(action) else {
                throw JobServiceError.invalidWire
            }
            try JobServiceValidation.identity(code)
            if !(object["client_attempt_id"] is NSNull) {
                try JobServiceStrictJSON.uuid(object["client_attempt_id"])
                guard let context, (object["client_attempt_id"] as? String).flatMap(UUID.init(uuidString:)) == context.clientAttemptID else {
                    throw JobServiceError.identityMismatch
                }
            }
            if !(object["job_id"] is NSNull) {
                try JobServiceStrictJSON.uuid(object["job_id"])
                if let jobID, (object["job_id"] as? String).flatMap(UUID.init(uuidString:)) != jobID { throw JobServiceError.identityMismatch }
            }
            throw JobServiceError.server(status: response.status, code: code, action: action)
        }
        return response.body
    }

    private static let wireLimit = 64 * 1_024
    private static let jobKeys = ["contract_id", "principal_id", "service_scope_id", "job_id", "client_attempt_id", "revision",
        "state", "input_manifest_sha256", "algorithm_source_sha256", "processing_profile_id", "external_effect_state",
        "cancel_requested", "cancel_effect", "result", "error_code"]
    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    static func validateFrameNames(in manifest: Data) throws {
        let json = try JSONDecoder().decode(ResearchJSONValue.self, from: manifest)
        let frames = try json.list("assets").flatMap { try $0.list("frames") }
        var names = Set<String>()
        for frame in frames {
            let id = try frame.text("frame_id")
            guard id != "manifest", id != "request_context", !id.isEmpty, names.insert(id).inserted,
                  id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                      || $0 == 45 || $0 == 95 }) else { throw JobServiceError.invalidPayload }
        }
    }
}

/// Narrow wire-envelope parser guard: duplicate keys and non-integer numeric tokens are rejected
/// before JSONDecoder can coerce 1.0 into an Int. It is not a general algorithm JSON validator.
private enum JobServiceStrictJSON {
    static func object(_ data: Data, required: [String]) throws -> [String: Any] {
        var scanner = Scanner(bytes: Array(data)); try scanner.document()
        let object = try JSONSerialization.jsonObject(with: data)
        try keys(object, required: required)
        return object as! [String: Any]
    }
    static func keys(_ value: Any?, required: [String]) throws {
        guard let object = value as? [String: Any], Set(object.keys) == Set(required) else { throw JobServiceError.invalidWire }
    }
    static func uuid(_ value: Any?) throws {
        guard let text = value as? String, text.utf8.count == 36, let id = UUID(uuidString: text),
              id.uuidString.lowercased() == text.lowercased() else { throw JobServiceError.invalidWire }
    }
    private struct Scanner {
        let bytes: [UInt8]
        var index = 0
        mutating func document() throws { try value(depth: 0); space(); guard index == bytes.count else { throw JobServiceError.invalidWire } }
        mutating func space() { while index < bytes.count, [9, 10, 13, 32].contains(bytes[index]) { index += 1 } }
        mutating func take(_ byte: UInt8) -> Bool { space(); if index < bytes.count, bytes[index] == byte { index += 1; return true }; return false }
        mutating func string() throws -> String {
            space(); let start = index
            guard take(34) else { throw JobServiceError.invalidWire }
            var escaped = false
            while index < bytes.count {
                let byte = bytes[index]; index += 1
                if byte == 34 && !escaped { return try JSONDecoder().decode(String.self, from: Data(bytes[start..<index])) }
                if byte == 92 && !escaped { escaped = true } else { escaped = false }
            }
            throw JobServiceError.invalidWire
        }
        mutating func value(depth: Int) throws {
            guard depth <= 24 else { throw JobServiceError.invalidWire }; space()
            guard index < bytes.count else { throw JobServiceError.invalidWire }
            if bytes[index] == 34 { _ = try string(); return }
            if take(123) {
                if take(125) { return }; var keys = Set<String>()
                repeat {
                    let key = try string(); guard keys.insert(key).inserted, take(58) else { throw JobServiceError.invalidWire }
                    try value(depth: depth + 1)
                } while take(44)
                guard take(125) else { throw JobServiceError.invalidWire }; return
            }
            if take(91) {
                if take(93) { return }
                repeat { try value(depth: depth + 1) } while take(44)
                guard take(93) else { throw JobServiceError.invalidWire }; return
            }
            for literal in ["true", "false", "null"] {
                let token = Array(literal.utf8)
                if index + token.count <= bytes.count, Array(bytes[index..<(index + token.count)]) == token { index += token.count; return }
            }
            let start = index
            if bytes[index] == 45 { index += 1 }
            guard index < bytes.count, (48...57).contains(bytes[index]) else { throw JobServiceError.invalidWire }
            if bytes[index] == 48 { index += 1 } else { while index < bytes.count, (48...57).contains(bytes[index]) { index += 1 } }
            guard Int(String(decoding: bytes[start..<index], as: UTF8.self)) != nil else { throw JobServiceError.invalidWire }
            // A decimal/exponent remains unconsumed and will fail the enclosing separator/end check.
        }
    }
}
