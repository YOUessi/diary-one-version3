import Foundation

/// APP097, BE001 a2de53b: version-configured identities, not a grant of upload consent.
struct JobServiceAuthorization: Codable, Equatable, Sendable {
    let authorizedOrigin: URL
    let contractID: String
    let principalID: String
    let serviceScopeID: String
    let algorithmSourceSHA256: String
    let processingProfileID: String
    let resultSchemaSHA256: String
    /// Bound when the execution profile is authorized, not learned from a later
    /// preflight. Missing in historical V0.1 journals means the original hard cap.
    let profileMaxResultBytes: Int?

    init(authorizedOrigin: URL, contractID: String, principalID: String, serviceScopeID: String,
         algorithmSourceSHA256: String, processingProfileID: String, resultSchemaSHA256: String,
         profileMaxResultBytes: Int? = nil) throws {
        self.authorizedOrigin = try JobServiceValidation.origin(authorizedOrigin)
        self.contractID = contractID; self.principalID = principalID; self.serviceScopeID = serviceScopeID
        self.algorithmSourceSHA256 = algorithmSourceSHA256; self.processingProfileID = processingProfileID
        self.resultSchemaSHA256 = resultSchemaSHA256
        self.profileMaxResultBytes = profileMaxResultBytes
        try validate()
    }

    func validate() throws {
        _ = try JobServiceValidation.origin(authorizedOrigin)
        try JobServiceValidation.contract(contractID)
        for value in [principalID, serviceScopeID, processingProfileID] {
            try JobServiceValidation.identity(value, contractID: contractID)
        }
        try JobServiceValidation.hash(algorithmSourceSHA256)
        try JobServiceValidation.hash(resultSchemaSHA256)
        if let profileMaxResultBytes {
            guard (1...Int(Int32.max)).contains(profileMaxResultBytes) else { throw JobServiceError.invalidWire }
        } else if contractID == JobServiceValidation.contractV02 {
            throw JobServiceError.invalidWire
        }
    }
}

struct JobServicePart: Codable, Equatable, Sendable {
    let relativePath: String
    let sha256: String
    let byteCount: Int
    enum CodingKeys: String, CodingKey {
        case relativePath = "relative_path", sha256, byteCount = "byte_count"
    }
}

struct JobServiceContext: Codable, Equatable, Sendable {
    let contractID: String
    let principalID: String
    let serviceScopeID: String
    let clientAttemptID: UUID
    let algorithmSourceSHA256: String
    let processingProfileID: String
    let manifestSHA256: String
    let parts: [JobServicePart]
    var priorAttemptID: UUID? = nil
    enum CodingKeys: String, CodingKey {
        case contractID = "contract_id", principalID = "principal_id", serviceScopeID = "service_scope_id"
        case clientAttemptID = "client_attempt_id", algorithmSourceSHA256 = "algorithm_source_sha256"
        case processingProfileID = "processing_profile_id", manifestSHA256 = "manifest_sha256", parts
        case priorAttemptID = "prior_attempt_id"
    }

    static func make(authorization: JobServiceAuthorization, clientAttemptID: UUID,
                     payload: ResearchEvidencePayload) throws -> Self {
        let value = Self(contractID: authorization.contractID, principalID: authorization.principalID,
                         serviceScopeID: authorization.serviceScopeID, clientAttemptID: clientAttemptID,
                         algorithmSourceSHA256: authorization.algorithmSourceSHA256,
                         processingProfileID: authorization.processingProfileID,
                         manifestSHA256: payload.request.manifestSHA256,
                         parts: payload.parts.map { .init(relativePath: $0.relativePath,
                             sha256: PinnedResearchSchema.digest($0.data), byteCount: $0.data.count) }
                            .sorted { $0.relativePath.utf8.lexicographicallyPrecedes($1.relativePath.utf8) })
        try value.validate(authorization: authorization)
        return value
    }

    func validate(authorization: JobServiceAuthorization) throws {
        try authorization.validate()
        guard contractID == authorization.contractID, principalID == authorization.principalID,
              serviceScopeID == authorization.serviceScopeID,
              algorithmSourceSHA256 == authorization.algorithmSourceSHA256,
              processingProfileID == authorization.processingProfileID else { throw JobServiceError.identityMismatch }
        try JobServiceValidation.hash(manifestSHA256)
        guard !parts.isEmpty, parts.count <= 1_201,
              parts == parts.sorted(by: { $0.relativePath.utf8.lexicographicallyPrecedes($1.relativePath.utf8) }),
              Set(parts.map(\.relativePath)).count == parts.count,
              priorAttemptID != clientAttemptID else { throw JobServiceError.invalidWire }
        for part in parts {
            try JobServiceValidation.path(part.relativePath)
            try JobServiceValidation.hash(part.sha256)
            guard part.byteCount > 0, part.byteCount <= 66 * 1_024 * 1_024 else { throw JobServiceError.invalidWire }
        }
        guard let manifest = parts.first(where: { $0.relativePath == "bundle.json" }),
              manifest.sha256 == manifestSHA256, manifest.byteCount <= 2 * 1_024 * 1_024 else { throw JobServiceError.invalidWire }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(contractID, forKey: .contractID); try c.encode(principalID, forKey: .principalID)
        try c.encode(serviceScopeID, forKey: .serviceScopeID)
        try c.encode(clientAttemptID.uuidString.lowercased(), forKey: .clientAttemptID)
        try c.encode(algorithmSourceSHA256, forKey: .algorithmSourceSHA256)
        try c.encode(processingProfileID, forKey: .processingProfileID)
        try c.encode(manifestSHA256, forKey: .manifestSHA256); try c.encode(parts, forKey: .parts)
        try c.encodeIfPresent(priorAttemptID?.uuidString.lowercased(), forKey: .priorAttemptID)
    }
}

struct JobServiceAttempt: Codable, Equatable, Sendable {
    let contractID: String
    let principalID: String
    let serviceScopeID: String
    let clientAttemptID: UUID
    let revision: Int
    let admissionState: String
    let jobID: UUID?
    let cancelRequested: Bool
    let cancelEffect: String
    let errorCode: String?
    enum CodingKeys: String, CodingKey {
        case contractID = "contract_id", principalID = "principal_id", serviceScopeID = "service_scope_id"
        case clientAttemptID = "client_attempt_id", revision, admissionState = "admission_state", jobID = "job_id"
        case cancelRequested = "cancel_requested", cancelEffect = "cancel_effect", errorCode = "error_code"
    }

    func validate(context: JobServiceContext, authorization: JobServiceAuthorization) throws {
        try context.validate(authorization: authorization)
        try JobServiceValidation.binding(contractID, principalID, serviceScopeID, clientAttemptID, context)
        guard revision > 0, ["RECEIVING", "ACCEPTED", "REJECTED", "CANCELLED", "RECONCILIATION_REQUIRED"].contains(admissionState),
              admissionState != "ACCEPTED" || jobID != nil,
              !["RECEIVING", "REJECTED", "RECONCILIATION_REQUIRED"].contains(admissionState) || jobID == nil else {
            throw JobServiceError.invalidWire
        }
        try JobServiceValidation.cancellation(requested: cancelRequested, effect: cancelEffect)
        guard (admissionState == "CANCELLED") == (cancelEffect == "PREVENTED_START") else { throw JobServiceError.invalidWire }
        if let errorCode { try JobServiceValidation.identity(errorCode) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(contractID, forKey: .contractID); try c.encode(principalID, forKey: .principalID)
        try c.encode(serviceScopeID, forKey: .serviceScopeID); try c.encode(clientAttemptID, forKey: .clientAttemptID)
        try c.encode(revision, forKey: .revision); try c.encode(admissionState, forKey: .admissionState)
        try c.encode(jobID, forKey: .jobID); try c.encode(cancelRequested, forKey: .cancelRequested)
        try c.encode(cancelEffect, forKey: .cancelEffect); try c.encode(errorCode, forKey: .errorCode)
    }
}

struct JobServiceResultDescriptor: Codable, Equatable, Sendable {
    let sha256: String
    let byteCount: Int
    let schemaSHA256: String
    enum CodingKeys: String, CodingKey { case sha256, byteCount = "byte_count", schemaSHA256 = "schema_sha256" }
}

struct JobServiceJob: Codable, Equatable, Sendable {
    let contractID: String
    let principalID: String
    let serviceScopeID: String
    let jobID: UUID
    let clientAttemptID: UUID
    let revision: Int
    let state: String
    let inputManifestSHA256: String
    let algorithmSourceSHA256: String
    let processingProfileID: String
    let externalEffectState: String
    let cancelRequested: Bool
    let cancelEffect: String
    let result: JobServiceResultDescriptor?
    let errorCode: String?
    enum CodingKeys: String, CodingKey {
        case contractID = "contract_id", principalID = "principal_id", serviceScopeID = "service_scope_id"
        case jobID = "job_id", clientAttemptID = "client_attempt_id", revision, state
        case inputManifestSHA256 = "input_manifest_sha256", algorithmSourceSHA256 = "algorithm_source_sha256"
        case processingProfileID = "processing_profile_id", externalEffectState = "external_effect_state"
        case cancelRequested = "cancel_requested", cancelEffect = "cancel_effect", result, errorCode = "error_code"
    }

    func validate(context: JobServiceContext, authorization: JobServiceAuthorization) throws {
        try context.validate(authorization: authorization)
        try JobServiceValidation.binding(contractID, principalID, serviceScopeID, clientAttemptID, context)
        guard inputManifestSHA256 == context.manifestSHA256, algorithmSourceSHA256 == context.algorithmSourceSHA256,
              processingProfileID == context.processingProfileID else { throw JobServiceError.identityMismatch }
        guard revision > 0, ["QUEUED", "RUNNING", "COMPLETED", "FAILED", "CANCELLED", "RECONCILIATION_REQUIRED"].contains(state),
              ["NOT_STARTED", "POSSIBLY_INCURRED", "REPORTED"].contains(externalEffectState),
              (state == "COMPLETED") == (result != nil),
              !["QUEUED", "CANCELLED"].contains(state) || externalEffectState == "NOT_STARTED",
              !["RUNNING", "COMPLETED", "RECONCILIATION_REQUIRED"].contains(state) || externalEffectState != "NOT_STARTED" else {
            throw JobServiceError.invalidWire
        }
        try JobServiceValidation.cancellation(requested: cancelRequested, effect: cancelEffect)
        guard (state == "CANCELLED") == (cancelEffect == "PREVENTED_START") else { throw JobServiceError.invalidWire }
        guard cancelEffect != "ALREADY_FINISHED" || ["COMPLETED", "FAILED"].contains(state) else { throw JobServiceError.invalidWire }
        if let result {
            try JobServiceValidation.hash(result.sha256)
            let originalLimit = min(authorization.profileMaxResultBytes ?? 12 * 1_024 * 1_024, 12 * 1_024 * 1_024)
            guard result.byteCount > 0, result.byteCount <= originalLimit,
                  result.schemaSHA256 == authorization.resultSchemaSHA256 else { throw JobServiceError.invalidWire }
        }
        if let errorCode { try JobServiceValidation.identity(errorCode) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(contractID, forKey: .contractID); try c.encode(principalID, forKey: .principalID)
        try c.encode(serviceScopeID, forKey: .serviceScopeID); try c.encode(jobID, forKey: .jobID)
        try c.encode(clientAttemptID, forKey: .clientAttemptID); try c.encode(revision, forKey: .revision)
        try c.encode(state, forKey: .state); try c.encode(inputManifestSHA256, forKey: .inputManifestSHA256)
        try c.encode(algorithmSourceSHA256, forKey: .algorithmSourceSHA256); try c.encode(processingProfileID, forKey: .processingProfileID)
        try c.encode(externalEffectState, forKey: .externalEffectState); try c.encode(cancelRequested, forKey: .cancelRequested)
        try c.encode(cancelEffect, forKey: .cancelEffect); try c.encode(result, forKey: .result)
        try c.encode(errorCode, forKey: .errorCode)
    }
}

enum JobServiceError: Error, Equatable {
    case unauthorizedOrigin, identityMismatch, invalidWire, notAccepting, invalidPayload, preflightMismatch
    case http(Int), responseType, responseSize, resultIntegrity
    case server(status: Int, code: String, action: String)
}

enum JobServiceValidation {
    static let contractV01 = "diary_one_jobs_draft_v0.1"
    static let contractV02 = "diary_one_jobs_draft_v0.2"
    static func contract(_ value: String) throws {
        guard value == contractV01 || value == contractV02 else { throw JobServiceError.invalidWire }
    }
    static func origin(_ url: URL) throws -> URL {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false), c.scheme?.lowercased() == "https",
              let host = c.host, !host.isEmpty, c.user == nil, c.password == nil,
              c.query == nil, c.fragment == nil, c.percentEncodedPath.isEmpty || c.percentEncodedPath == "/",
              c.port == nil || (1...65535).contains(c.port!) else { throw JobServiceError.unauthorizedOrigin }
        c.scheme = "https"; c.host = host.lowercased(); c.port = c.port == 443 ? nil : c.port; c.path = ""
        guard let normalized = c.url else { throw JobServiceError.unauthorizedOrigin }
        return normalized
    }
    static func identity(_ value: String) throws {
        guard !value.isEmpty, value.utf8.count <= 256,
              value.utf8.allSatisfy({ (33...126).contains($0) }) else { throw JobServiceError.invalidWire }
    }
    static func identity(_ value: String, contractID: String) throws {
        try contract(contractID)
        if contractID == contractV02 {
            guard !value.isEmpty, value.utf8.count <= 128,
                  value.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
                      || (97...122).contains($0) || $0 == 45 || $0 == 95 }) else {
                throw JobServiceError.invalidWire
            }
        } else { try identity(value) }
    }
    static func hash(_ value: String) throws {
        guard value.utf8.count == 64, value.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw JobServiceError.invalidWire
        }
    }
    static func path(_ value: String) throws {
        let components = value.split(separator: "/", omittingEmptySubsequences: false)
        guard !value.isEmpty, value.utf8.count <= 512, !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }),
              value.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                  || [45, 46, 47, 95].contains($0) }) else { throw JobServiceError.invalidWire }
    }
    static func binding(_ contract: String, _ principal: String, _ scope: String, _ attempt: UUID,
                        _ context: JobServiceContext) throws {
        guard contract == context.contractID, principal == context.principalID,
              scope == context.serviceScopeID, attempt == context.clientAttemptID else { throw JobServiceError.identityMismatch }
    }
    static func cancellation(requested: Bool, effect: String) throws {
        guard ["NONE", "PREVENTED_START", "NOT_CONFIRMED", "ALREADY_FINISHED"].contains(effect),
              requested == (effect != "NONE") else { throw JobServiceError.invalidWire }
    }
}
