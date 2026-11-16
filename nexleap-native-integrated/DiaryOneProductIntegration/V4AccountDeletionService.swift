import Foundation
import Security

/// Two-step, explicit account deletion. No call is made by constructing this
/// service, inspecting a status, signing out, or opening the privacy page.
actor V4AccountDeletionService {
    struct Confirmation: Equatable, Sendable {
        let scope: String
        let operationID: UUID
        let expiresAt: Date
    }
    enum Failure: Error { case confirmationRequired, unconfirmedServerResult, cleanupRequired, busy }
    typealias DeleteOperation = @Sendable () async throws -> Void
    typealias StatusOperation = @Sendable (String) async throws -> Bool
    private enum Phase: String, Codable { case requested, serverConfirmed, localCleared, completed }
    private struct Record: Codable {
        let version: Int
        let scope: String
        let operationID: UUID
        let credentialHash: String
        let recoverySecret: String?
        var phase: Phase
    }
    private let scope: String
    private let accountRoot: URL
    private let stateRoot: URL
    private let client: V4BFFClient
    private let operation: DeleteOperation?
    private let statusOperation: StatusOperation?
    private var pending: (ticket: Confirmation, credential: V4Credential)?
    private var working = false
    private var idleWaiters: [CheckedContinuation<Void, Never>] = []

    init(scope: String, accountRoot: URL, stateRoot: URL, client: V4BFFClient, operation: DeleteOperation? = nil, statusOperation: StatusOperation? = nil) {
        self.scope = scope; self.accountRoot = accountRoot; self.stateRoot = stateRoot
        self.client = client; self.operation = operation; self.statusOperation = statusOperation
    }
    static func live(scope: String, client: V4BFFClient) throws -> V4AccountDeletionService {
        let scoped = try client.scoped(to: scope)
        let root = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
        return .init(scope: scope, accountRoot: root,
            stateRoot: root.deletingLastPathComponent().appendingPathComponent("DiaryOneNativeDeletionReceipts"), client: scoped)
    }
    static func recoveryScopes() throws -> [String] {
        // UI fixtures must never scan production app data.
        guard !ProcessInfo.processInfo.arguments.contains("-ui-testing") else { return [] }
        let root = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNativeDeletionReceipts")
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        let info = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else { throw V4IntegrationError.invalidResponse }
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil }
        guard files.count <= 256 else { throw V4IntegrationError.resourceLimit }
        return files.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }
    func hasUnconfirmedRequest() throws -> Bool { try record()?.phase == .requested }
    func waitUntilIdle() async {
        guard working else { return }
        await withCheckedContinuation { idleWaiters.append($0) }
    }
    func blocksLocalWork() throws -> Bool {
        guard let saved = try record() else { return false }
        return saved.phase != .completed
    }
    func prepare() throws -> Confirmation {
        guard !working else { throw Failure.busy }
        try validateTargets()
        let credential = try currentCredential()
        let previous = try record()
        let id: UUID
        if let previous, previous.phase != .completed {
            guard previous.phase == .requested else { throw Failure.cleanupRequired }
            guard previous.credentialHash == digest(credential) else { throw Failure.unconfirmedServerResult }
            id = previous.operationID
        } else { id = UUID() }
        let ticket = Confirmation(scope: scope, operationID: id, expiresAt: Date().addingTimeInterval(300))
        pending = (ticket, credential)
        return ticket
    }
    func confirm(_ ticket: Confirmation) async throws {
        guard !working else { throw Failure.busy }
        guard let pending, pending.ticket == ticket, ticket.scope == scope, ticket.expiresAt > Date() else {
            throw Failure.confirmationRequired
        }
        guard try currentCredential() == pending.credential else { throw CancellationError() }
        working = true
        defer {
            working = false; self.pending = nil
            let waiters = idleWaiters; idleWaiters.removeAll()
            for waiter in waiters { waiter.resume() }
        }
        let prior = try record()
        let recoverySecret = try (prior?.phase == .requested ? prior?.recoverySecret : nil) ?? Self.newRecoverySecret()
        var saved = Record(version: 1, scope: scope, operationID: ticket.operationID,
            credentialHash: digest(pending.credential),
            recoverySecret: recoverySecret,
            phase: .requested)
        try persist(saved)
        // An error or lost response retains requested state and all local data.
        // A 401 on retry is not proof that this account was deleted.
        do {
            if let operation { try await operation() }
            else { try await V4BackendServices(client: client).deleteAccountOnServer(recoverySecret: saved.recoverySecret) }
        } catch V4IntegrationError.server(409) {
            // BFF explicitly refuses before deletion while cloud jobs are active.
            // Only remove this exact request marker, never a newer operation.
            if try record()?.operationID == saved.operationID { try FileManager.default.removeItem(at: file) }
            throw V4IntegrationError.server(409)
        }
        // Persist explicit success even if the task was cancelled immediately
        // after the server reply. Cleanup can then resume without another DELETE.
        saved.phase = .serverConfirmed
        try persist(saved)
        try cleanup(saved)
    }
    /// A random recovery capability can confirm committed deletion even after
    /// the server revoked the login. A missing/expired receipt is never success.
    @discardableResult func recoverUnconfirmedDeletion() async throws -> Bool {
        guard !working else { throw Failure.busy }
        guard var saved = try record(), saved.phase == .requested,
              let secret = saved.recoverySecret else { return false }
        working = true
        defer {
            working = false
            let waiters = idleWaiters; idleWaiters.removeAll()
            for waiter in waiters { waiter.resume() }
        }
        let confirmed: Bool
        if let statusOperation { confirmed = try await statusOperation(secret) }
        else { confirmed = try await V4BackendServices(client: client).accountDeletionConfirmed(recoverySecret: secret) }
        guard confirmed else { return false }
        saved.phase = .serverConfirmed
        try persist(saved)
        try cleanup(saved)
        return true
    }
    @discardableResult func recoverConfirmedCleanup() throws -> Bool {
        guard !working else { throw Failure.busy }
        guard let saved = try record(), saved.phase == .serverConfirmed || saved.phase == .localCleared else { return false }
        try cleanup(saved)
        return true
    }
    private static func newRecoverySecret() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw V4IntegrationError.credentials
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
    private var file: URL { stateRoot.appendingPathComponent(scope + ".json") }
    private func currentCredential() throws -> V4Credential {
        try Task.checkCancellation()
        guard client.expectedScope == scope, let credential = try client.vault.read(), credential.scope == scope else {
            throw V4IntegrationError.unauthorized
        }
        return credential
    }
    private func digest(_ value: V4Credential) -> String {
        PinnedResearchSchema.digest(Data((value.scope + ":" + value.token).utf8))
    }
    private func validateTargets() throws {
        // Normalize the parents directly. Foundation can rewrite /private/var differently for missing and existing children.
        guard UUID(uuidString: scope) != nil,
              accountRoot.isFileURL, stateRoot.isFileURL,
              accountRoot.standardizedFileURL.lastPathComponent == "DiaryOneNative-" + scope,
              stateRoot.standardizedFileURL.lastPathComponent == "DiaryOneNativeDeletionReceipts",
              accountRoot.deletingLastPathComponent().standardizedFileURL == stateRoot.deletingLastPathComponent().standardizedFileURL,
              accountRoot.standardizedFileURL.path != stateRoot.standardizedFileURL.path else {
            throw V4IntegrationError.configuration
        }
    }
    private func record() throws -> Record? {
        try validateTargets()
        guard FileManager.default.fileExists(atPath: stateRoot.path) else { return nil }
        try directory(stateRoot)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              (info.fileSize ?? Int.max) <= 16 * 1024 else { throw V4IntegrationError.invalidResponse }
        let saved = try JSONDecoder().decode(Record.self, from: Data(contentsOf: file))
        guard saved.version == 1, saved.scope == scope, saved.credentialHash.count == 64,
              saved.credentialHash.allSatisfy({ "0123456789abcdef".contains($0) }),
              saved.recoverySecret == nil || (saved.recoverySecret?.count == 64 &&
                  saved.recoverySecret!.allSatisfy({ "0123456789abcdef".contains($0) })) else {
            throw V4IntegrationError.invalidResponse
        }
        return saved
    }
    private func persist(_ saved: Record) throws {
        try validateTargets()
        try FileManager.default.createDirectory(at: stateRoot, withIntermediateDirectories: true)
        try directory(stateRoot)
        var root = stateRoot, values = URLResourceValues(); values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        try JSONEncoder().encode(saved).write(to: file,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    private func cleanup(_ original: Record) throws {
        try validateTargets()
        guard original.scope == scope, original.phase == .serverConfirmed || original.phase == .localCleared else {
            throw Failure.unconfirmedServerResult
        }
        var saved = original
        if saved.phase == .serverConfirmed {
            if FileManager.default.fileExists(atPath: accountRoot.path) {
                try directory(accountRoot)
                try FileManager.default.removeItem(at: accountRoot)
            }
            UserDefaults.standard.removePersistentDomain(forName: "com.nexleap.diaryone." + scope)
            saved.phase = .localCleared
            try persist(saved)
        }
        // A fresh login, including one for the same scope, must survive an older
        // deletion's cleanup. Compare-and-remove is serialized with vault saves.
        if let credential = try client.vault.read(), credential.scope == scope, digest(credential) == saved.credentialHash {
            _ = try client.vault.remove(ifMatching: credential)
        }
        saved.phase = .completed
        try persist(saved)
    }
    private func directory(_ url: URL) throws {
        // The same URL can name a different directory entry when cleanup resumes.
        let type = try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
        guard type == .typeDirectory else { throw V4IntegrationError.invalidResponse }
    }
}
