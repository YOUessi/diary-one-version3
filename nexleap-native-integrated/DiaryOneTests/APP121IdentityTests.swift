import XCTest
@testable import DiaryOneInternal

@MainActor final class APP121IdentityTests: XCTestCase {
    private func fixture() -> (URL, UserDefaults, DemoIdentityGateway, NexleapIdentityController) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("APP121-" + UUID().uuidString)
        let defaults = UserDefaults(suiteName: "APP121-" + UUID().uuidString)!
        let gateway = DemoIdentityGateway(fileURL: root.appendingPathComponent("identity.json"))
        return (root, defaults, gateway, NexleapIdentityController(gateway: gateway, defaults: defaults))
    }
    func testFirstUseRestoreLogoutPreservesUnrelatedLocalData() async throws {
        let (root, defaults, gateway, controller) = fixture()
        await controller.restore(); XCTAssertEqual(controller.phase, .signedOut)
        await controller.signIn(.apple); XCTAssertEqual(controller.phase, .setup)
        controller.completeSetup(); XCTAssertEqual(controller.phase, .ready)
        let userFile = root.appendingPathComponent("user-story.txt")
        try Data("untouched".utf8).write(to: userFile)
        let restored = NexleapIdentityController(gateway: gateway, defaults: defaults)
        await restored.restore(); XCTAssertEqual(restored.phase, .ready)
        await restored.signOut(); XCTAssertEqual(restored.phase, .signedOut)
        XCTAssertEqual(try String(contentsOf: userFile, encoding: .utf8), "untouched")
        let signedOutSession = try await gateway.restore()
        XCTAssertNil(signedOutSession)
        await restored.signIn(.google); XCTAssertEqual(restored.phase, .ready)
    }
    func testEmailInvalidWrongCorrectAndBack() async {
        let (_, _, _, controller) = fixture()
        await controller.restore()
        await controller.requestCode(email: "not-an-email")
        XCTAssertEqual(controller.failure, .invalidEmail); XCTAssertEqual(controller.phase, .signedOut)
        await controller.requestCode(email: "person@example.com")
        XCTAssertEqual(controller.phase, .emailCode); XCTAssertEqual(controller.challenge?.emailHint, "•••@example.com")
        await controller.verify("000000"); XCTAssertEqual(controller.failure, .invalidCode)
        XCTAssertEqual(controller.phase, .emailCode)
        controller.cancelAuthentication(); XCTAssertEqual(controller.phase, .signedOut); XCTAssertNil(controller.challenge)
        await controller.requestCode(email: "person@example.com")
        await controller.verify("123456"); XCTAssertEqual(controller.phase, .setup)
    }
    func testResendExpiryAndOldChallengeAreRejected() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("session.json")
        var date = Date(timeIntervalSince1970: 1_000)
        let gateway = DemoIdentityGateway(fileURL: url, now: { date })
        let first = try await gateway.requestCode(email: "demo@example.com")
        do { _ = try await gateway.requestCode(email: "demo@example.com"); XCTFail() } catch { XCTAssertEqual(error as? NexleapIdentityFailure, .rateLimited) }
        date.addTimeInterval(31)
        let next = try await gateway.requestCode(email: "demo@example.com")
        do { _ = try await gateway.verify(code: "123456", challenge: first); XCTFail() } catch { XCTAssertEqual(error as? NexleapIdentityFailure, .expiredCode) }
        date.addTimeInterval(301)
        do { _ = try await gateway.verify(code: "123456", challenge: next); XCTFail() } catch { XCTAssertEqual(error as? NexleapIdentityFailure, .expiredCode) }
    }
    func testCorruptDemoMarkerFailsClosed() async throws {
        let (root, _, _, controller) = fixture()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("bad data".utf8).write(to: root.appendingPathComponent("identity.json"))
        await controller.restore()
        XCTAssertEqual(controller.phase, .signedOut); XCTAssertEqual(controller.failure, .persistence)
    }
    func testSessionExpiryImmediatelyRemovesProtectedState() async {
        let (_, _, _, controller) = fixture()
        await controller.restore(); await controller.signIn(.apple); controller.completeSetup()
        controller.sessionDidExpire()
        XCTAssertEqual(controller.phase, .signedOut); XCTAssertNil(controller.session)
        XCTAssertEqual(controller.failure, .expiredSession)
    }
    func testSevenGuideStepsNoOldNineSecondClaim() {
        XCTAssertEqual(NexleapBasicsStep.all.count, 7)
        XCTAssertEqual(Set(NexleapBasicsStep.all.map(\.id)).count, 7)
        XCTAssertTrue(NexleapBasicsStep.all[5].bodyEN.contains("at least 10 seconds"))
        XCTAssertFalse(NexleapBasicsStep.all.contains { $0.bodyEN.contains("9 seconds") })
    }
    func testGuideNavigationCannotOverrunAtEitherEnd() {
        XCTAssertEqual(NexleapBasicsStep.boundedIndex(0, movingBy: -1), 0)
        XCTAssertEqual(NexleapBasicsStep.boundedIndex(6, movingBy: 1), 6)
        XCTAssertEqual(NexleapBasicsStep.boundedIndex(2, movingBy: 1), 3)
        XCTAssertEqual(NexleapBasicsStep.boundedIndex(2, movingBy: -1), 1)
        XCTAssertEqual(NexleapBasicsStep.boundedIndex(Int.max, movingBy: Int.max), 6)
        XCTAssertEqual(NexleapBasicsStep.boundedIndex(Int.min, movingBy: Int.min), 0)
    }
    func testTransientZeroGeometryNeverCreatesNegativeMediaFrames() {
        for size in [CGSize.zero, CGSize(width: 20, height: 80), CGSize(width: -1, height: -1),
                     CGSize(width: CGFloat.infinity, height: CGFloat.nan)] {
            let height = DemoLayoutMetrics.viewerHeight(size)
            XCTAssertTrue(height.isFinite); XCTAssertGreaterThanOrEqual(height, 0)
            XCTAssertGreaterThanOrEqual(DemoLayoutMetrics.portraitHeight(width: size.width, horizontalInsets: 40), 0)
            XCTAssertGreaterThanOrEqual(DemoLayoutMetrics.available(size.width, subtracting: 12), 0)
        }
        XCTAssertEqual(DemoLayoutMetrics.portraitHeight(width: 415, horizontalInsets: 40), 500)
        XCTAssertEqual(DemoLayoutMetrics.viewerHeight(CGSize(width: 407, height: 860)), 500)
    }
    func testLateSignInDoesNotResurrectExpiredSession() async {
        let gateway = DelayedIdentityGateway()
        let controller = NexleapIdentityController(gateway: gateway, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await controller.restore()
        let pending = Task { await controller.signIn(.apple) }
        while gateway.continuation == nil { await Task.yield() }
        controller.sessionDidExpire()
        gateway.continuation?.resume(returning: .init(id: "late", scopeID: "late", mode: .demonstration, provider: .apple))
        await pending.value
        XCTAssertEqual(controller.phase, .signedOut); XCTAssertNil(controller.session)
    }
    func testLogoutFailurePreservesSessionAndInvalidScopeFailsClosed() async {
        let gateway = DelayedIdentityGateway()
        let controller = NexleapIdentityController(gateway: gateway, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await controller.restore()
        let pending = Task { await controller.signIn(.apple) }
        while gateway.continuation == nil { await Task.yield() }
        gateway.continuation?.resume(returning: .init(id: "ok", scopeID: "demo", mode: .demonstration, provider: .apple))
        await pending.value; controller.completeSetup()
        await controller.signOut()
        XCTAssertEqual(controller.phase, .ready); XCTAssertEqual(controller.session?.id, "ok")
        XCTAssertEqual(controller.failure, .offline)
        controller.cancelAuthentication(); gateway.continuation = nil
        let invalid = Task { await controller.signIn(.apple) }
        while gateway.continuation == nil { await Task.yield() }
        gateway.continuation?.resume(returning: .init(id: "bad", scopeID: "", mode: .authenticated, provider: .apple))
        await invalid.value
        XCTAssertEqual(controller.phase, .signedOut); XCTAssertNil(controller.session)
        XCTAssertEqual(controller.failure, .unavailable)
    }
    func testChapterFeedbackPersistsPerResultAndCorruptDataIsNotOverwritten() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("APP121-feedback-" + UUID().uuidString)
        let store = FileChapterFeedbackStore(root: root)
        let ref = MemoryReference(dayID: "d", resultID: "r", revisionID: "v", chapterID: "c")
        let value = ChapterFeedback(reference: ref, reason: .wrongTimeOrPlace, note: "It was evening.", savedAt: .now)
        try await store.save(value)
        let loaded = try await FileChapterFeedbackStore(root: root).load(for: ref)
        XCTAssertEqual(value, loaded)
        let other = try await store.load(for: .init(dayID: "d", resultID: "r2", revisionID: "v", chapterID: "c"))
        XCTAssertNil(other)
        let path = root.appendingPathComponent(ref.id + ".json")
        try Data("corrupt".utf8).write(to: path)
        do { try await store.save(value); XCTFail("Must not overwrite unreadable feedback") } catch {}
        XCTAssertEqual(try String(contentsOf: path, encoding: .utf8), "corrupt")
    }
}

@MainActor private final class DelayedIdentityGateway: NexleapIdentityGateway {
    let mode = NexleapIdentityMode.demonstration
    var continuation: CheckedContinuation<NexleapIdentitySession, Error>?
    func restore() async throws -> NexleapIdentitySession? { nil }
    func signIn(provider: NexleapIdentityProvider) async throws -> NexleapIdentitySession {
        try await withCheckedThrowingContinuation { continuation = $0 }
    }
    func requestCode(email: String) async throws -> NexleapEmailChallenge { throw NexleapIdentityFailure.offline }
    func verify(code: String, challenge: NexleapEmailChallenge) async throws -> NexleapIdentitySession { throw NexleapIdentityFailure.offline }
    func signOut(session: NexleapIdentitySession) async throws { throw NexleapIdentityFailure.offline }
    func cancelAuthentication() {}
}
