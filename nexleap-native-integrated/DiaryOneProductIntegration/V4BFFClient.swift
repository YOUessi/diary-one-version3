import Foundation
import Security

enum V4IntegrationError: Error {
    case configuration, credentials, unauthorized, server(Int), rateLimited(TimeInterval)
    case invalidResponse, invalidLocalMedia, derivedMediaUnavailable, resourceLimit, unavailableModel, backendUnavailable([String]), incompatibleBackend
}

enum V4RetryAfter {
    static func delay(_ value: String?, now: Date = Date()) -> TimeInterval {
        guard let value else { return 60 }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let seconds = Double(trimmed), seconds.isFinite, seconds >= 0 { return min(86400, max(1, seconds)) }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        if let date = format.date(from: trimmed) { return min(86400, max(1, date.timeIntervalSince(now))) }
        return 60
    }
}

/// Tokens stay in Keychain. The UI receives only a server-owned scope descriptor.
struct V4Credential: Codable, Sendable, Equatable {
    let token: String
    let scope: String
    let provider: NexleapIdentityProvider
}

struct V4CredentialVault: Sendable {
    private static let accessLock = NSRecursiveLock()
    let account: String
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.nexleap.diaryone.v4", kSecAttrAccount as String: account]
    }
    func read() throws -> V4Credential? {
        Self.accessLock.lock(); defer { Self.accessLock.unlock() }
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw V4IntegrationError.credentials }
        return try JSONDecoder().decode(V4Credential.self, from: data)
    }
    func save(_ value: V4Credential) throws {
        Self.accessLock.lock(); defer { Self.accessLock.unlock() }
        let data = try JSONEncoder().encode(value)
        let updated = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecItemNotFound {
            var q = query
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw V4IntegrationError.credentials }
        } else if updated != errSecSuccess { throw V4IntegrationError.credentials }
    }
    func remove() throws {
        Self.accessLock.lock(); defer { Self.accessLock.unlock() }
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw V4IntegrationError.credentials }
    }
    @discardableResult func remove(ifMatching expected: V4Credential) throws -> Bool {
        Self.accessLock.lock(); defer { Self.accessLock.unlock() }
        guard try read() == expected else { return false }
        try remove()
        return true
    }
}

struct V4MultipartPart: Sendable {
    let name: String
    let filename: String?
    let mime: String
    let data: Data
}

struct V4BFFClient: Sendable {
    let baseURL: URL
    let vault: V4CredentialVault
    let expectedScope: String?
    private static let transport = URLSession(configuration: .ephemeral, delegate: V4NoRedirect(), delegateQueue: nil)
    private let sessionTransport: URLSession

    init(baseURL: URL, vault: V4CredentialVault, expectedScope: String? = nil, transport: URLSession? = nil) throws {
        guard baseURL.scheme == "https", baseURL.host != nil, baseURL.user == nil,
              baseURL.password == nil, baseURL.query == nil, baseURL.fragment == nil else { throw V4IntegrationError.configuration }
        self.baseURL = baseURL; self.vault = vault; self.expectedScope = expectedScope
        self.sessionTransport = transport ?? Self.transport
    }
    func scoped(to scope: String) throws -> V4BFFClient {
        guard UUID(uuidString: scope) != nil, expectedScope == nil || expectedScope == scope else {
            throw V4IntegrationError.configuration
        }
        return try .init(baseURL: baseURL, vault: vault, expectedScope: scope, transport: sessionTransport)
    }

    /// Bind a response to the exact credential that sent it, including renewals
    /// for the same account. An obsolete response must not expire a new login.
    private func checkCurrentCredential(for request: URLRequest, authenticated: Bool) throws {
        try Task.checkCancellation()
        guard authenticated else { return }
        guard let credential = try vault.read(),
              request.value(forHTTPHeaderField: "Authorization") == "Bearer " + credential.token,
              expectedScope == nil || expectedScope == credential.scope else { throw CancellationError() }
    }

    private func request(_ path: String, method: String, authenticated: Bool) throws -> URLRequest {
        let diagnostic = ["health", "ready"].contains(path) && method == "GET" && !authenticated
        guard (path.hasPrefix("v1/") || diagnostic), !path.contains("..") else { throw V4IntegrationError.configuration }
        var result = URLRequest(url: baseURL.appendingPathComponent(path))
        result.httpMethod = method
        result.timeoutInterval = 90
        result.setValue("application/json", forHTTPHeaderField: "Accept")
        if authenticated {
            guard let credential = try vault.read() else { throw V4IntegrationError.unauthorized }
            if let expectedScope, credential.scope != expectedScope { throw V4IntegrationError.unauthorized }
            result.setValue("Bearer " + credential.token, forHTTPHeaderField: "Authorization")
        }
        return result
    }

    func json<T: Decodable & Sendable>(_ type: T.Type, path: String, method: String = "GET",
                                       body: Data? = nil, authenticated: Bool = true,
                                       token: String? = nil, deletionReceipt: String? = nil) async throws -> T {
        var req = try request(path, method: method, authenticated: authenticated)
        if let deletionReceipt {
            guard deletionReceipt.count == 64,
                  deletionReceipt.allSatisfy({ "0123456789abcdef".contains($0) }),
                  (path == "v1/account" && method == "DELETE" && authenticated) ||
                  (path == "v1/account/deletion-status" && method == "POST" && !authenticated) else {
                throw V4IntegrationError.configuration
            }
            req.setValue(deletionReceipt, forHTTPHeaderField: "X-Deletion-Receipt")
        }
        if let token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body { req.httpBody = body; req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let data: Data, response: URLResponse
        do { (data, response) = try await sessionTransport.data(for: req) }
        catch { try checkCurrentCredential(for: req, authenticated: authenticated); throw error }
        try checkCurrentCredential(for: req, authenticated: authenticated)
        try validate(response, allowReadinessUnavailable: path == "ready" && method == "GET" && !authenticated)
        return try V4ResponseDecoder.decode(type, from: data, maximumBytes: 16 * 1_024 * 1_024)
    }

    func submit(_ parts: [V4MultipartPart], maximumBytes: Int = V4ChapterEditor.product.maxRequestBytes) async throws -> V4Submission {
        let (data, _) = try await upload(parts, path: "v1/day-revisions", accept: "application/json", timeout: 90, maximumBytes: maximumBytes)
        return try V4ResponseDecoder.decode(V4Submission.self, from: data, maximumBytes: 16 * 1_024 * 1_024)
    }

    func analyzeProbes<T: Decodable & Sendable>(_ type: T.Type, parts: [V4MultipartPart]) async throws -> T {
        let (data, _) = try await upload(parts, path: "v1/evidence/semantic-analyze", accept: "application/json", timeout: 180)
        return try V4ResponseDecoder.decode(type, from: data, maximumBytes: 2 * 1_024 * 1_024)
    }

    func render(_ parts: [V4MultipartPart], path: String, mime: String) async throws -> (Data, Bool) {
        guard ["v1/share/daily-recap/render", "v1/share/collage/render", "v1/share/illustrated/render"].contains(path),
              ["video/mp4", "image/jpeg"].contains(mime) else { throw V4IntegrationError.configuration }
        let (data, response) = try await upload(parts, path: path, accept: mime, timeout: 300)
        guard response.mimeType == mime, data.count <= 64 * 1_024 * 1_024 else { throw V4IntegrationError.invalidResponse }
        if mime == "image/jpeg" {
            guard data.prefix(2) == Data([0xff, 0xd8]) else { throw V4IntegrationError.invalidResponse }
        } else {
            guard data.count >= 12, data.subdata(in: 4..<8) == Data("ftyp".utf8) else { throw V4IntegrationError.invalidResponse }
        }
        return (data, response.value(forHTTPHeaderField: "X-Recap-Has-Audio") == "true")
    }

    private func upload(_ parts: [V4MultipartPart], path: String, accept: String,
                        timeout: TimeInterval, maximumBytes: Int = 128 * 1_024 * 1_024) async throws -> (Data, HTTPURLResponse) {
        let boundary = "DiaryOne-" + UUID().uuidString
        let body = try V4MultipartBody(parts: parts, boundary: boundary, maximumBytes: maximumBytes)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".multipart")
        guard FileManager.default.createFile(atPath: file.path, contents: nil,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forWritingTo: file)
        do { try body.write(to: handle); try handle.close() }
        catch { try? handle.close(); throw error }
        var req = try request(path, method: "POST", authenticated: true)
        req.timeoutInterval = timeout
        req.setValue(accept, forHTTPHeaderField: "Accept")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let data: Data, response: URLResponse
        do { (data, response) = try await sessionTransport.upload(for: req, fromFile: file) }
        catch { try checkCurrentCredential(for: req, authenticated: true); throw error }
        try checkCurrentCredential(for: req, authenticated: true)
        try validate(response)
        guard let http = response as? HTTPURLResponse else { throw V4IntegrationError.invalidResponse }
        return (data, http)
    }

    private func validate(_ response: URLResponse, allowReadinessUnavailable: Bool = false) throws {
        guard let http = response as? HTTPURLResponse else { throw V4IntegrationError.invalidResponse }
        if http.statusCode == 401 { throw V4IntegrationError.unauthorized }
        if http.statusCode == 429 { throw V4IntegrationError.rateLimited(V4RetryAfter.delay(http.value(forHTTPHeaderField: "Retry-After"))) }
        guard (200...299).contains(http.statusCode) || (allowReadinessUnavailable && http.statusCode == 503)
        else { throw V4IntegrationError.server(http.statusCode) }
        // Never forward credentials to another origin through a redirect.
        guard http.url?.host == baseURL.host, http.url?.port == baseURL.port, http.url?.scheme == "https" else { throw V4IntegrationError.invalidResponse }
    }
}

private final class V4NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct V4Submission: Codable, Sendable {
    let jobID: String
    let revisionID: String
    enum CodingKeys: String, CodingKey { case jobID = "job_id", revisionID = "day_revision_id" }
}

@MainActor final class V4IdentityGateway: NexleapIdentityGateway {
    let mode = NexleapIdentityMode.authenticated
    let client: V4BFFClient
    private var pending: (challenge: NexleapEmailChallenge, email: String)?
    private var generation = UUID()
    typealias ProviderToken = @MainActor (NexleapIdentityProvider) async throws -> String
    private let providerToken: ProviderToken?
    private let cancelProvider: (@MainActor () -> Void)?
    init(client: V4BFFClient, providerToken: ProviderToken? = nil, cancelProvider: (@MainActor () -> Void)? = nil) {
        self.client = client; self.providerToken = providerToken; self.cancelProvider = cancelProvider
    }

    private struct Session: Decodable, Sendable { let scope_id: String; let mode: String }
    private struct OTP: Decodable, Sendable { let ok: Bool; let ttl_seconds: Int }
    private struct Login: Decodable, Sendable { let session_token: String }
    private struct OK: Decodable, Sendable { let ok: Bool }

    func restore() async throws -> NexleapIdentitySession? {
        guard let credential = try client.vault.read() else { return nil }
        do {
            let session = try await client.json(Session.self, path: "v1/auth/session")
            guard try client.vault.read() == credential else { throw CancellationError() }
            guard session.mode == "authenticated", session.scope_id == credential.scope else { throw V4IntegrationError.unauthorized }
            return descriptor(credential)
        } catch V4IntegrationError.unauthorized {
            guard try client.vault.remove(ifMatching: credential) else { throw CancellationError() }
            return nil
        }
    }
    func requestCode(email: String) async throws -> NexleapEmailChallenge {
        let operation = generation
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let result: OTP
        do {
            result = try await client.json(OTP.self, path: "v1/auth/otp/request", method: "POST",
                body: JSONSerialization.data(withJSONObject: ["email": email]), authenticated: false)
        } catch { throw loginFailure(error, invalidInput: .invalidEmail) }
        guard operation == generation, result.ok else { throw NexleapIdentityFailure.cancelled }
        let challenge = NexleapEmailChallenge(id: UUID().uuidString, emailHint: email,
            resendAfter: Date().addingTimeInterval(60), expiresAt: Date().addingTimeInterval(Double(result.ttl_seconds)), demonstrationCode: nil)
        pending = (challenge, email)
        return challenge
    }
    func verify(code: String, challenge: NexleapEmailChallenge) async throws -> NexleapIdentitySession {
        guard let pending, pending.challenge == challenge, challenge.expiresAt > Date() else { throw NexleapIdentityFailure.expiredCode }
        let operation = generation
        let result: Login
        do {
            result = try await client.json(Login.self, path: "v1/auth/otp/verify", method: "POST",
                body: JSONSerialization.data(withJSONObject: ["email": pending.email, "code": code]), authenticated: false)
        } catch { throw loginFailure(error, invalidInput: .invalidCode) }
        return try await commit(token: result.session_token, provider: .email, operation: operation)
    }
    func signIn(provider: NexleapIdentityProvider) async throws -> NexleapIdentitySession {
        guard provider != .email, let providerToken else { throw NexleapIdentityFailure.unavailable }
        let operation = generation
        do {
            let token = try await providerToken(provider)
            guard operation == generation else { throw NexleapIdentityFailure.cancelled }
            let login = try await client.json(Login.self, path: "v1/auth/oauth", method: "POST",
                body: JSONSerialization.data(withJSONObject: ["provider": provider.rawValue, "identity_token": token]), authenticated: false)
            return try await commit(token: login.session_token, provider: provider, operation: operation)
        } catch { throw loginFailure(error, invalidInput: .unavailable) }
    }
    private func commit(token: String, provider: NexleapIdentityProvider, operation: UUID) async throws -> NexleapIdentitySession {
        try Task.checkCancellation()
        let session = try await client.json(Session.self, path: "v1/auth/session", authenticated: false, token: token)
        try Task.checkCancellation()
        guard operation == generation, UUID(uuidString: session.scope_id) != nil, session.mode == "authenticated" else { throw NexleapIdentityFailure.cancelled }
        let credential = V4Credential(token: token, scope: session.scope_id, provider: provider)
        try client.vault.save(credential); pending = nil
        return descriptor(credential)
    }
    func signOut(session: NexleapIdentitySession) async throws {
        cancelAuthentication()
        guard let credential = try client.vault.read(), credential.scope == session.scopeID else {
            throw NexleapIdentityFailure.expiredSession
        }
        let operation = generation
        do {
            let result: OK
            do { result = try await client.json(OK.self, path: "v1/auth/logout", method: "POST") }
            catch V4IntegrationError.unauthorized {
                // Already expired on the server, but only remove this login.
                guard operation == generation, try client.vault.read() == credential else { throw CancellationError() }
                guard try client.vault.remove(ifMatching: credential) else { throw CancellationError() }
                return
            }
            guard result.ok else { throw V4IntegrationError.invalidResponse }
            guard operation == generation, try client.vault.read() == credential else { throw CancellationError() }
            guard try client.vault.remove(ifMatching: credential) else { throw CancellationError() }
        } catch { throw loginFailure(error, invalidInput: .unavailable) }
    }
    func cancelAuthentication() { generation = UUID(); pending = nil; cancelProvider?() }
    private func loginFailure(_ error: Error, invalidInput: NexleapIdentityFailure) -> NexleapIdentityFailure {
        if let failure = error as? NexleapIdentityFailure { return failure }
        if let network = error as? URLError { return network.code == .cancelled ? .cancelled : .offline }
        if error is CancellationError { return .cancelled }
        if let failure = error as? V4IntegrationError {
            switch failure {
            case .server(400), .server(422): return invalidInput
            case .server(429), .rateLimited: return .rateLimited
            case .unauthorized: return .expiredSession
            case .credentials: return .persistence
            default: break
            }
        }
        return .unavailable
    }
    private func descriptor(_ value: V4Credential) -> NexleapIdentitySession {
        .init(id: value.scope, scopeID: value.scope, mode: .authenticated, provider: value.provider)
    }
}
