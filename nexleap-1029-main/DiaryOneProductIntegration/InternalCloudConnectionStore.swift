import Foundation
import Security

enum InternalCloudConnectionError: LocalizedError, Equatable {
    case invalidProfile
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidProfile:
            "The Internal cloud connection profile is invalid."
        case .keychain:
            "The Internal cloud connection could not be opened from this device."
        }
    }
}

/// Internal-target configuration only. The live endpoint, bearer and staging
/// certificate pin are stored together so a stale value cannot be mixed with a
/// newer service identity.
struct InternalCloudConnectionProfile: Codable, Equatable, Sendable {
    let endpoint: URL
    let bearerToken: String
    let certificateSHA256: String

    init(endpoint: URL, bearerToken: String, certificateSHA256: String) throws {
        let normalized = try JobServiceValidation.origin(endpoint)
        guard !bearerToken.isEmpty, bearerToken.utf8.count <= 4_096,
              bearerToken.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw InternalCloudConnectionError.invalidProfile
        }
        let pin: ResearchCertificatePin
        do { pin = try ResearchCertificatePin(hexSHA256: certificateSHA256) }
        catch { throw InternalCloudConnectionError.invalidProfile }
        self.endpoint = normalized
        self.bearerToken = bearerToken
        self.certificateSHA256 = pin.hexSHA256
    }

    func validated() throws -> Self {
        try Self(endpoint: endpoint, bearerToken: bearerToken, certificateSHA256: certificateSHA256)
    }

    func serviceConfiguration() throws -> ResearchServiceConfiguration {
        try ResearchServiceConfiguration(baseURL: endpoint, bearerToken: bearerToken)
    }

    func transport() throws -> ResearchHTTPTransport {
        guard let host = endpoint.host else { throw InternalCloudConnectionError.invalidProfile }
        return try .pinnedURLSession(
            pin: ResearchCertificatePin(hexSHA256: certificateSHA256),
            host: host
        )
    }
}

/// A single, ThisDeviceOnly generic-password record. No profile field is
/// written to UserDefaults, logs, source code or an iCloud-synchronizable item.
actor InternalCloudConnectionStore {
    private let service: String
    private let account = "owner-device-profile-v1"

    init(service: String = "com.nexleap.diaryone.internal.cloud-job-v1") {
        self.service = service
    }

    func load() throws -> InternalCloudConnectionProfile? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data, data.count <= 8 * 1_024 else {
            throw InternalCloudConnectionError.keychain(status)
        }
        do {
            let decoded = try JSONDecoder().decode(InternalCloudConnectionProfile.self, from: data)
            return try decoded.validated()
        } catch let error as InternalCloudConnectionError {
            throw error
        } catch {
            throw InternalCloudConnectionError.invalidProfile
        }
    }

    func save(_ profile: InternalCloudConnectionProfile) throws {
        let checked = try profile.validated()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(checked)
        guard data.count <= 8 * 1_024 else { throw InternalCloudConnectionError.invalidProfile }
        var item = baseQuery()
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecAttrSynchronizable as String] = false
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let replacement = [kSecValueData as String: data]
            let updated = SecItemUpdate(baseQuery() as CFDictionary, replacement as CFDictionary)
            guard updated == errSecSuccess else { throw InternalCloudConnectionError.keychain(updated) }
        } else if status != errSecSuccess {
            throw InternalCloudConnectionError.keychain(status)
        }
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw InternalCloudConnectionError.keychain(status)
        }
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false
        ]
    }
}
