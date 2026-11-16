import AuthenticationServices
import Foundation
import UIKit
#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

/// Authorizes through platform SDKs; the existing identity gateway exchanges
/// only the resulting identity token with BFF. It never creates a demo session.
@MainActor final class V4PlatformSignIn: NSObject, ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding {
    private var generation = UUID()
    private var busy = false
    private var appleController: ASAuthorizationController?
    private var appleWindow: UIWindow?
    private var appleState: String?
    private var appleContinuation: CheckedContinuation<String, Error>?

    func token(for provider: NexleapIdentityProvider) async throws -> String {
        guard !busy, let window = Self.window() else { throw NexleapIdentityFailure.unavailable }
        busy = true
        let operation = generation
        defer { if generation == operation { busy = false } }
        return try await withTaskCancellationHandler {
            let token: String
            switch provider {
            case .apple:
                guard Bundle.main.object(forInfoDictionaryKey: "DiaryOneAppleSignInEnabled") as? Bool == true else {
                    throw NexleapIdentityFailure.unavailable
                }
                token = try await apple(window: window)
            case .google:
                token = try await google(window: window)
            case .email:
                throw NexleapIdentityFailure.unavailable
            }
            try Task.checkCancellation()
            guard generation == operation else { throw NexleapIdentityFailure.cancelled }
            guard !token.isEmpty else { throw NexleapIdentityFailure.unavailable }
            return token
        } onCancel: {
            Task { @MainActor [weak self] in
                if self?.generation == operation { self?.cancel() }
            }
        }
    }

    func cancel() {
        generation = UUID(); busy = false
        let pending = appleContinuation
        appleContinuation = nil
        appleController?.delegate = nil
        appleController?.presentationContextProvider = nil
        appleController = nil; appleState = nil; appleWindow = nil
        pending?.resume(throwing: NexleapIdentityFailure.cancelled)
    }

    func handle(_ url: URL) -> Bool {
        #if canImport(GoogleSignIn)
        return GIDSignIn.sharedInstance.handle(url)
        #else
        return false
        #endif
    }

    private func apple(window: UIWindow) async throws -> String {
        try Task.checkCancellation()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.email]
        let state = UUID().uuidString
        request.state = state
        let controller = ASAuthorizationController(authorizationRequests: [request])
        appleController = controller; appleWindow = window; appleState = state
        controller.delegate = self; controller.presentationContextProvider = self
        return try await withCheckedThrowingContinuation { continuation in
            appleContinuation = continuation
            controller.performRequests()
        }
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        appleWindow ?? ASPresentationAnchor()
    }
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard controller === appleController else { return }
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              credential.state == appleState, let data = credential.identityToken,
              let token = String(data: data, encoding: .utf8), !token.isEmpty else {
            finishApple(.failure(NexleapIdentityFailure.unavailable)); return
        }
        finishApple(.success(token))
    }
    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        guard controller === appleController else { return }
        let failure: NexleapIdentityFailure = (error as? ASAuthorizationError)?.code == .canceled ? .cancelled : .unavailable
        finishApple(.failure(failure))
    }
    private func finishApple(_ result: Result<String, Error>) {
        let pending = appleContinuation
        appleContinuation = nil; appleController = nil; appleState = nil; appleWindow = nil
        pending?.resume(with: result)
    }

    private func google(window: UIWindow) async throws -> String {
        #if canImport(GoogleSignIn)
        guard let clientID = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String,
              clientID.hasSuffix(".apps.googleusercontent.com"),
              let root = window.rootViewController else { throw NexleapIdentityFailure.unavailable }
        let expectedScheme = "com.googleusercontent.apps." + clientID.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        let urlTypes = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        guard urlTypes.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains(expectedScheme) == true }) else {
            throw NexleapIdentityFailure.unavailable
        }
        var presenter = root
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed { presenter = presented }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let token = result.user.idToken?.tokenString, !token.isEmpty else { throw NexleapIdentityFailure.unavailable }
            return token
        } catch {
            let failure = error as NSError
            if failure.domain == kGIDSignInErrorDomain && failure.code == -5 { throw NexleapIdentityFailure.cancelled }
            throw error
        }
        #else
        throw NexleapIdentityFailure.unavailable
        #endif
    }

    private static func window() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        return scenes.flatMap(\.windows).first { $0.isKeyWindow }
    }
}
