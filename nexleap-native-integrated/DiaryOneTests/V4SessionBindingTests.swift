import XCTest
import Foundation
@testable import DiaryOneInternal

private final class SessionBindingProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var action: ((URLRequest) throws -> (Int, Data))?
    static func install(_ handler: @escaping (URLRequest) throws -> (Int, Data)) {
        lock.lock(); defer { lock.unlock() }; action = handler
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); let handler = Self.action; Self.lock.unlock()
        do {
            let (status, data) = try XCTUnwrap(handler)(request)
            let response = try XCTUnwrap(HTTPURLResponse(url: XCTUnwrap(request.url), statusCode: status,
                httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]))
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

final class V4SessionBindingTests: XCTestCase {
    private struct Receipt: Decodable, Sendable { let ok: Bool }
    private func fixture() throws -> (V4CredentialVault, V4BFFClient, V4Credential, URLSession) {
        let vault = V4CredentialVault(account: "session-binding-test-" + UUID().uuidString)
        let credential = V4Credential(token: "old-token", scope: UUID().uuidString, provider: .email)
        try vault.save(credential)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SessionBindingProtocol.self]
        let transport = URLSession(configuration: configuration)
        let client = try V4BFFClient(baseURL: XCTUnwrap(URL(string: "https://example.invalid")),
            vault: vault, expectedScope: credential.scope, transport: transport)
        return (vault, client, credential, transport)
    }

    func testUnchangedCredentialAcceptsResponse() async throws {
        let (vault, client, credential, transport) = try fixture()
        defer { try? vault.remove(); transport.invalidateAndCancel() }
        SessionBindingProtocol.install { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer old-token")
            return (200, Data(#"{"ok":true}"#.utf8))
        }
        let response = try await client.json(Receipt.self, path: "v1/auth/logout", method: "POST")
        XCTAssertTrue(response.ok)
        XCTAssertEqual(try vault.read(), credential)
    }
    func testMalformedSuccessfulResponseDoesNotMasqueradeAsOfflineOrClearLogin() async throws {
        let (vault, client, credential, transport) = try fixture()
        defer { try? vault.remove(); transport.invalidateAndCancel() }
        SessionBindingProtocol.install { _ in (200, Data("{".utf8)) }
        do {
            _ = try await client.json(Receipt.self, path: "v1/auth/session")
            XCTFail("Invalid payload")
        } catch V4IntegrationError.invalidResponse {}
        XCTAssertEqual(try vault.read(), credential)
    }
    func testMissingSuccessfulResponseFieldIsAnExplicitProtocolFailure() async throws {
        let (vault, client, credential, transport) = try fixture()
        defer { try? vault.remove(); transport.invalidateAndCancel() }
        SessionBindingProtocol.install { _ in (200, Data("{}".utf8)) }
        do {
            _ = try await client.json(Receipt.self, path: "v1/auth/session")
            XCTFail("Missing required field")
        } catch V4IntegrationError.invalidResponse {}
        XCTAssertEqual(try vault.read(), credential)
    }

    func testOldUnauthorizedResponseCannotExpireNewAccount() async throws {
        let (vault, client, _, transport) = try fixture()
        defer { try? vault.remove(); transport.invalidateAndCancel() }
        let replacement = V4Credential(token: "new-token", scope: UUID().uuidString, provider: .google)
        SessionBindingProtocol.install { _ in
            try vault.save(replacement)
            return (401, Data("{}".utf8))
        }
        do {
            _ = try await client.json(Receipt.self, path: "v1/auth/session")
            XCTFail("An old request must be cancelled")
        } catch is CancellationError {} // Do not return unauthorized to the new account's runtime.
        XCTAssertEqual(try vault.read(), replacement)
    }

    func testSameAccountNewLoginAlsoRejectsOldSuccessfulResponse() async throws {
        let (vault, client, original, transport) = try fixture()
        defer { try? vault.remove(); transport.invalidateAndCancel() }
        let replacement = V4Credential(token: "renewed-token", scope: original.scope, provider: .email)
        SessionBindingProtocol.install { _ in
            try vault.save(replacement)
            return (200, Data(#"{"ok":true}"#.utf8))
        }
        do {
            _ = try await client.json(Receipt.self, path: "v1/auth/logout", method: "POST")
            XCTFail("Scope equality alone is insufficient")
        } catch is CancellationError {}
        XCTAssertEqual(try vault.read(), replacement)
    }

    @MainActor func testLogoutRejectsFalseReceiptWithoutRemovingCredentials() async throws {
        let (vault, client, credential, transport) = try fixture()
        defer { try? vault.remove(); transport.invalidateAndCancel() }
        SessionBindingProtocol.install { _ in (200, Data(#"{"ok":false}"#.utf8)) }
        let gateway = V4IdentityGateway(client: client)
        do {
            try await gateway.signOut(session: .init(id: credential.scope, scopeID: credential.scope,
                mode: .authenticated, provider: .email))
            XCTFail("A false receipt must not sign the user out")
        } catch let error as NexleapIdentityFailure { XCTAssertEqual(error, .unavailable) }
        XCTAssertEqual(try vault.read(), credential)
    }

    @MainActor func testExpiredSessionLogoutRemovesOnlyCurrentCredentials() async throws {
        let (vault, client, credential, transport) = try fixture()
        defer { try? vault.remove(); transport.invalidateAndCancel() }
        SessionBindingProtocol.install { _ in (401, Data("{}".utf8)) }
        let gateway = V4IdentityGateway(client: client)
        try await gateway.signOut(session: .init(id: credential.scope, scopeID: credential.scope,
            mode: .authenticated, provider: .email))
        XCTAssertNil(try vault.read())
    }

    @MainActor func testSuccessfulLogoutRemovesCurrentCredentials() async throws {
        let (vault, client, credential, transport) = try fixture()
        defer { try? vault.remove(); transport.invalidateAndCancel() }
        SessionBindingProtocol.install { _ in (200, Data(#"{"ok":true}"#.utf8)) }
        try await V4IdentityGateway(client: client).signOut(session: .init(id: credential.scope,
            scopeID: credential.scope, mode: .authenticated, provider: .email))
        XCTAssertNil(try vault.read())
    }

    @MainActor func testOldLogoutNeverRemovesNewLogin() async throws {
        let (vault, client, credential, transport) = try fixture()
        defer { try? vault.remove(); transport.invalidateAndCancel() }
        let replacement = V4Credential(token: "another-login", scope: credential.scope, provider: .email)
        SessionBindingProtocol.install { _ in
            try vault.save(replacement)
            return (200, Data(#"{"ok":true}"#.utf8))
        }
        do {
            try await V4IdentityGateway(client: client).signOut(session: .init(id: credential.scope,
                scopeID: credential.scope, mode: .authenticated, provider: .email))
            XCTFail("Obsolete logout must not complete against a new login")
        } catch let error as NexleapIdentityFailure { XCTAssertEqual(error, .cancelled) }
        XCTAssertEqual(try vault.read(), replacement)
    }

    @MainActor func testOfflineLogoutRetainsSessionForRetry() async throws {
        let (vault, client, credential, transport) = try fixture()
        defer { try? vault.remove(); transport.invalidateAndCancel() }
        SessionBindingProtocol.install { _ in throw URLError(.notConnectedToInternet) }
        do {
            try await V4IdentityGateway(client: client).signOut(session: .init(id: credential.scope,
                scopeID: credential.scope, mode: .authenticated, provider: .email))
            XCTFail("Offline failure should remain visible and retryable")
        } catch let error as NexleapIdentityFailure { XCTAssertEqual(error, .offline) }
        XCTAssertEqual(try vault.read(), credential)
    }
}
