import Foundation
import Observation
import SwiftUI

enum NexleapIdentityMode: String, Codable, Sendable { case demonstration, authenticated }
enum NexleapIdentityProvider: String, Codable, Sendable { case apple, google, email }

/// UI receives an opaque identity descriptor, NEVER a provider token or password.
/// A production adapter owns Keychain credentials and server-authoritative scope.
struct NexleapIdentitySession: Codable, Equatable, Sendable {
    let id: String
    let scopeID: String
    let mode: NexleapIdentityMode
    let provider: NexleapIdentityProvider
}

struct NexleapEmailChallenge: Equatable, Sendable {
    let id: String
    let emailHint: String
    let resendAfter: Date
    let expiresAt: Date
    let demonstrationCode: String?
}

enum NexleapIdentityFailure: Error, Equatable {
    case invalidEmail, invalidCode, expiredCode, rateLimited, offline, cancelled, expiredSession, persistence, unavailable
    func message(_ language: D1AppLanguage) -> String {
        switch self {
        case .invalidEmail: language.text("Enter a valid email address.", "请输入有效的邮箱地址。")
        case .invalidCode: language.text("That code doesn’t match. Check the six digits and try again.", "验证码不匹配，请检查六位数字后重试。")
        case .expiredCode: language.text("This code has expired. Request a new one.", "验证码已过期，请重新获取。")
        case .rateLimited: language.text("Please wait before requesting another code.", "请稍等片刻再重新获取验证码。")
        case .offline: language.text("Couldn’t connect. Your input is still here; try again when online.", "连接失败，输入内容仍保留，请联网后重试。")
        case .cancelled: language.text("Sign-in was cancelled. You can choose another method.", "登录已取消，可以选择其他方式。")
        case .expiredSession: language.text("Your session has ended. Sign in again to continue.", "会话已失效，请重新登录。")
        case .persistence: language.text("Couldn’t save this change on this phone. Please try again.", "无法在本机保存此次修改，请重试。")
        case .unavailable: language.text("Sign-in is unavailable right now. Please try again.", "暂时无法登录，请重试。")
        }
    }
}

/// Backend integration seam: replace the adapter, not the navigation or screens.
/// Challenge expiry/resend and identity scope are server-owned in production.
@MainActor protocol NexleapIdentityGateway {
    var mode: NexleapIdentityMode { get }
    func restore() async throws -> NexleapIdentitySession?
    func signIn(provider: NexleapIdentityProvider) async throws -> NexleapIdentitySession
    func requestCode(email: String) async throws -> NexleapEmailChallenge
    func verify(code: String, challenge: NexleapEmailChallenge) async throws -> NexleapIdentitySession
    func signOut(session: NexleapIdentitySession) async throws
    func cancelAuthentication()
}

/// Deliberately no URLSession, provider SDK, Photos or cloud capability here.
/// Only a demo marker is persisted; entered email is never written to disk.
@MainActor final class DemoIdentityGateway: NexleapIdentityGateway {
    let mode = NexleapIdentityMode.demonstration
    private let fileURL: URL
    private var challenge: NexleapEmailChallenge?
    private let now: () -> Date
    init(fileURL: URL, now: @escaping () -> Date = Date.init) { self.fileURL = fileURL; self.now = now }

    func restore() async throws -> NexleapIdentitySession? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let value = try JSONDecoder().decode(NexleapIdentitySession.self, from: Data(contentsOf: fileURL))
            guard value.mode == .demonstration, value.scopeID == "local-owner-demo" else { throw NexleapIdentityFailure.persistence }
            return value
        } catch { throw NexleapIdentityFailure.persistence }
    }
    func signIn(provider: NexleapIdentityProvider) async throws -> NexleapIdentitySession {
        guard provider != .email else { throw NexleapIdentityFailure.unavailable }
        return try commit(provider)
    }
    func requestCode(email: String) async throws -> NexleapEmailChallenge {
        guard Self.validEmail(email) else { throw NexleapIdentityFailure.invalidEmail }
        if let challenge, now() < challenge.resendAfter { throw NexleapIdentityFailure.rateLimited }
        let domain = email.split(separator: "@").last.map(String.init) ?? ""
        let value = NexleapEmailChallenge(id: UUID().uuidString, emailHint: "•••@" + domain,
            resendAfter: now().addingTimeInterval(30), expiresAt: now().addingTimeInterval(300), demonstrationCode: "123456")
        challenge = value
        return value
    }
    func verify(code: String, challenge value: NexleapEmailChallenge) async throws -> NexleapIdentitySession {
        guard challenge?.id == value.id, now() < value.expiresAt else { throw NexleapIdentityFailure.expiredCode }
        guard code == "123456" else { throw NexleapIdentityFailure.invalidCode }
        let session = try commit(.email)
        challenge = nil
        return session
    }
    func signOut(session: NexleapIdentitySession) async throws {
        // Remove ONLY this adapter's marker, never a data directory.
        do {
            if FileManager.default.fileExists(atPath: fileURL.path) { try FileManager.default.removeItem(at: fileURL) }
            challenge = nil
        } catch { throw NexleapIdentityFailure.persistence }
    }
    func cancelAuthentication() { challenge = nil }
    private func commit(_ provider: NexleapIdentityProvider) throws -> NexleapIdentitySession {
        let value = NexleapIdentitySession(id: UUID().uuidString, scopeID: "local-owner-demo", mode: .demonstration, provider: provider)
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return value
        } catch { throw NexleapIdentityFailure.persistence }
    }
    static func validEmail(_ email: String) -> Bool {
        email.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil && email.count <= 254
    }
}

@MainActor @Observable final class NexleapIdentityController {
    enum Phase: Equatable { case restoring, signedOut, emailCode, setup, ready }
    private(set) var phase: Phase = .restoring
    private(set) var session: NexleapIdentitySession?
    private(set) var challenge: NexleapEmailChallenge?
    private(set) var busy = false
    private(set) var failure: NexleapIdentityFailure?
    private let gateway: any NexleapIdentityGateway
    private let defaults: UserDefaults
    private var generation = 0
    private var requestedEmail = ""
    let mode: NexleapIdentityMode
    init(gateway: any NexleapIdentityGateway, defaults: UserDefaults) {
        self.gateway = gateway; self.defaults = defaults; self.mode = gateway.mode
    }
    func restore() async {
        guard phase == .restoring, !busy else { return }
        await perform { try await self.gateway.restore() } accept: { value in
            if let value { self.accept(value) } else { self.phase = .signedOut }
        }
        if phase == .restoring && !busy { phase = .signedOut }
    }
    func signIn(_ provider: NexleapIdentityProvider) async {
        guard phase == .signedOut else { return }
        await perform { try await self.gateway.signIn(provider: provider) } accept: { self.accept($0) }
    }
    func requestCode(email: String) async {
        guard phase == .signedOut || phase == .emailCode else { return }
        let cleaned = email.trimmingCharacters(in: .whitespacesAndNewlines)
        await perform { try await self.gateway.requestCode(email: cleaned) } accept: {
            self.requestedEmail = cleaned; self.challenge = $0; self.phase = .emailCode
        }
    }
    func resend() async { await requestCode(email: requestedEmail) }
    func verify(_ code: String) async {
        guard phase == .emailCode, let challenge else { return }
        await perform { try await self.gateway.verify(code: code, challenge: challenge) } accept: { self.accept($0) }
    }
    func cancelAuthentication() {
        generation += 1; gateway.cancelAuthentication(); busy = false
        session = nil; challenge = nil; requestedEmail = ""; failure = nil; phase = .signedOut
    }
    func completeSetup() {
        guard session != nil, phase == .setup else { return }
        defaults.set(true, forKey: "Nexleap041.introductionComplete")
        phase = .ready
    }
    func signOut() async {
        guard let session, phase == .ready else { return }
        await perform { try await self.gateway.signOut(session: session) } accept: { _ in
            self.generation += 1; self.session = nil; self.challenge = nil
            self.requestedEmail = ""; self.phase = .signedOut
        }
    }
    /// Adapter calls this AFTER invalidating its durable credentials on revocation
    /// or expiry. No old user data may render while the next scope is resolved.
    func sessionDidExpire() {
        generation += 1; gateway.cancelAuthentication(); session = nil; challenge = nil; requestedEmail = ""
        busy = false; phase = .signedOut; failure = .expiredSession
    }
    private func accept(_ value: NexleapIdentitySession) {
        guard value.mode == mode, !value.id.isEmpty, !value.scopeID.isEmpty else {
            session = nil; phase = .signedOut; failure = .unavailable
            return
        }
        session = value; challenge = nil; requestedEmail = ""
        phase = defaults.bool(forKey: "Nexleap041.introductionComplete") ? .ready : .setup
    }
    private func perform<T>(_ action: () async throws -> T, accept: (T) -> Void) async {
        guard !busy else { return }
        generation += 1; let request = generation; busy = true; failure = nil
        do {
            let value = try await action()
            guard request == generation else { return }
            busy = false; accept(value)
        } catch {
            guard request == generation else { return }
            busy = false; failure = error as? NexleapIdentityFailure ?? .unavailable
        }
    }
}

private struct NexleapIdentityEnvironmentKey: EnvironmentKey {
    static let defaultValue: NexleapIdentityController? = nil
}
extension EnvironmentValues {
    var nexleapIdentity: NexleapIdentityController? {
        get { self[NexleapIdentityEnvironmentKey.self] }
        set { self[NexleapIdentityEnvironmentKey.self] = newValue }
    }
}
