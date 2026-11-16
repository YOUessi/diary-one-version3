import Foundation
import Testing
@testable import DiaryOneInternal

@Suite("Internal cloud connection profile")
struct InternalCloudConnectionStoreTests {
    private let pin = String(repeating: "a", count: 64)

    @Test("normalizes HTTPS and rejects unsafe or incomplete values")
    func profileValidation() throws {
        let profile = try InternalCloudConnectionProfile(
            endpoint: #require(URL(string: "https://EXAMPLE.invalid:443/")),
            bearerToken: "synthetic-token",
            certificateSHA256: pin.uppercased()
        )
        #expect(profile.endpoint.absoluteString == "https://example.invalid")
        #expect(profile.certificateSHA256 == pin)

        for unsafe in ["http://example.invalid", "https://example.invalid/path", "https://a:b@example.invalid"] {
            #expect(throws: (any Error).self) {
                _ = try InternalCloudConnectionProfile(
                    endpoint: #require(URL(string: unsafe)),
                    bearerToken: "synthetic-token",
                    certificateSHA256: pin
                )
            }
        }
        #expect(throws: InternalCloudConnectionError.invalidProfile) {
            _ = try InternalCloudConnectionProfile(
                endpoint: #require(URL(string: "https://example.invalid")),
                bearerToken: "contains space",
                certificateSHA256: pin
            )
        }
    }

    @Test("round trips one isolated ThisDeviceOnly Keychain record")
    func keychainRoundTrip() async throws {
        let store = InternalCloudConnectionStore(
            service: "com.nexleap.diaryone.tests.cloud-profile.\(UUID().uuidString)"
        )
        let profile = try InternalCloudConnectionProfile(
            endpoint: #require(URL(string: "https://192.0.2.1")),
            bearerToken: "synthetic-test-token",
            certificateSHA256: pin
        )
        try await store.delete()
        #expect(try await store.load() == nil)
        try await store.save(profile)
        #expect(try await store.load() == profile)
        try await store.delete()
        #expect(try await store.load() == nil)
    }
}
