import Foundation
import XCTest
@testable import DiaryOneInternal

final class V4AccountDeletionTests: XCTestCase {
    private actor Calls {
        private(set) var count = 0
        func increment() { count += 1 }
    }
    private struct Fixture {
        let container: URL
        let root: URL
        let states: URL
        let vault: V4CredentialVault
        let credential: V4Credential
        let client: V4BFFClient
        var marker: URL { states.appendingPathComponent(credential.scope + ".json") }
        func service(_ operation: @escaping V4AccountDeletionService.DeleteOperation) -> V4AccountDeletionService {
            .init(scope: credential.scope, accountRoot: root, stateRoot: states, client: client, operation: operation)
        }
        func cleanup() {
            try? vault.remove()
            UserDefaults.standard.removePersistentDomain(forName: "com.nexleap.diaryone." + credential.scope)
            try? FileManager.default.removeItem(at: container)
        }
    }
    private func fixture() throws -> Fixture {
        let scope = UUID().uuidString, container = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = container.appendingPathComponent("DiaryOneNative-" + scope)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("RawAssets"), withIntermediateDirectories: true)
        try Data("app copy".utf8).write(to: root.appendingPathComponent("RawAssets/original.jpg"))
        try Data("outside source".utf8).write(to: container.appendingPathComponent("PhotosOriginal.jpg"))
        let vault = V4CredentialVault(account: "deletion-test-" + UUID().uuidString)
        let credential = V4Credential(token: "synthetic-deletion-token", scope: scope, provider: .email)
        try vault.save(credential)
        let client = try V4BFFClient(baseURL: XCTUnwrap(URL(string: "https://example.invalid")), vault: vault, expectedScope: scope)
        return .init(container: container, root: root, states: container.appendingPathComponent("DiaryOneNativeDeletionReceipts"),
            vault: vault, credential: credential, client: client)
    }

    func testOnlyExplicitConfirmationDeletesServerThenOwnedLocalData() async throws {
        let f = try fixture(); defer { f.cleanup() }
        let calls = Calls(), service = f.service { await calls.increment() }
        let domain = try XCTUnwrap(UserDefaults(suiteName: "com.nexleap.diaryone." + f.credential.scope))
        domain.set("value", forKey: "test")
        let ticket = try await service.prepare()
        let before = await calls.count
        XCTAssertEqual(before, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.root.path))
        try await service.confirm(ticket)
        let after = await calls.count
        XCTAssertEqual(after, 1)
        XCTAssertNil(try f.vault.read())
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.root.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.container.appendingPathComponent("PhotosOriginal.jpg").path))
        let state = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: f.marker)) as? [String: Any])
        XCTAssertEqual(state["phase"] as? String, "completed")
        XCTAssertFalse(String(decoding: try Data(contentsOf: f.marker), as: UTF8.self).contains(f.credential.token))
        XCTAssertNil(UserDefaults(suiteName: "com.nexleap.diaryone." + f.credential.scope)?.string(forKey: "test"))
    }

    func testActiveCloudJobRefusalPreservesDataAndDoesNotLeaveBlockingReceipt() async throws {
        let f = try fixture(); defer { f.cleanup() }
        let service = f.service { throw V4IntegrationError.server(409) }
        let ticket = try await service.prepare()
        do { try await service.confirm(ticket); XCTFail("Active jobs must refuse deletion") }
        catch V4IntegrationError.server(409) {}
        let blocked = try await service.blocksLocalWork()
        XCTAssertFalse(blocked)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.root.path))
        XCTAssertEqual(try f.vault.read(), f.credential)
    }

    func testLostResponseAndUnauthorizedRetryNeverMeanDeletionSucceeded() async throws {
        let f = try fixture(); defer { f.cleanup() }
        let service = f.service { throw URLError(.networkConnectionLost) }
        let ticket = try await service.prepare()
        do { try await service.confirm(ticket); XCTFail("Lost response must remain uncertain") }
        catch is URLError {}
        let retry = f.service { throw V4IntegrationError.unauthorized }
        let recovered = try await retry.recoverConfirmedCleanup()
        XCTAssertFalse(recovered)
        let next = try await retry.prepare()
        XCTAssertEqual(next.operationID, ticket.operationID)
        do { try await retry.confirm(next); XCTFail("401 is not a delete receipt") }
        catch V4IntegrationError.unauthorized {}
        let blocked = try await retry.blocksLocalWork()
        XCTAssertTrue(blocked)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.root.path))
        XCTAssertEqual(try f.vault.read(), f.credential)
    }

    func testNewOtherAccountCredentialAndDataSurviveOldAccountDeletion() async throws {
        let f = try fixture(); defer { f.cleanup() }
        let replacement = V4Credential(token: "new-account-token", scope: UUID().uuidString, provider: .google)
        let other = f.container.appendingPathComponent("DiaryOneNative-" + replacement.scope)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data("new account".utf8).write(to: other.appendingPathComponent("memory.json"))
        let vault = f.vault
        let service = f.service { try vault.save(replacement) }
        let ticket = try await service.prepare()
        try await service.confirm(ticket)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.root.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.appendingPathComponent("memory.json").path))
        XCTAssertEqual(try vault.read(), replacement)
    }

    func testFreshTokenForSameScopeIsNotRemovedByOlderCleanup() async throws {
        let f = try fixture(); defer { f.cleanup() }
        let replacement = V4Credential(token: "renewed-token", scope: f.credential.scope, provider: .email), vault = f.vault
        let service = f.service { try vault.save(replacement) }
        let ticket = try await service.prepare()
        try await service.confirm(ticket)
        XCTAssertEqual(try vault.read(), replacement)
        XCTAssertFalse(try vault.remove(ifMatching: f.credential))
        XCTAssertEqual(try vault.read(), replacement)
    }

    func testConfirmedCleanupFailureResumesWithoutRepeatingDeleteOrWipingRecreatedData() async throws {
        let f = try fixture(); defer { f.cleanup() }
        let parked = f.container.appendingPathComponent("parked-app-copy")
        try FileManager.default.moveItem(at: f.root, to: parked)
        try FileManager.default.createSymbolicLink(at: f.root, withDestinationURL: parked)
        let calls = Calls(), service = f.service { await calls.increment() }
        let ticket = try await service.prepare()
        do { try await service.confirm(ticket); XCTFail("Do not follow a deletion target symlink") }
        catch V4IntegrationError.invalidResponse {}
        XCTAssertTrue(FileManager.default.fileExists(atPath: parked.appendingPathComponent("RawAssets/original.jpg").path))
        try FileManager.default.removeItem(at: f.root) // Remove link, not its destination.
        try FileManager.default.moveItem(at: parked, to: f.root)
        let restored = f.service { await calls.increment() }
        let recovered = try await restored.recoverConfirmedCleanup()
        XCTAssertTrue(recovered)
        let count = await calls.count
        XCTAssertEqual(count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.root.path))
        try FileManager.default.createDirectory(at: f.root, withIntermediateDirectories: true)
        try Data("new data".utf8).write(to: f.root.appendingPathComponent("new.json"))
        let again = try await restored.recoverConfirmedCleanup()
        XCTAssertFalse(again)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.root.appendingPathComponent("new.json").path))
    }

    func testOldConfirmationCannotBeUsedAfterPreparingANewOne() async throws {
        let f = try fixture(); defer { f.cleanup() }
        let calls = Calls(), service = f.service { await calls.increment() }
        let first = try await service.prepare(), second = try await service.prepare()
        XCTAssertNotEqual(first.operationID, second.operationID)
        do { try await service.confirm(first); XCTFail("Stale confirmation") }
        catch V4AccountDeletionService.Failure.confirmationRequired {}
        let count = await calls.count
        XCTAssertEqual(count, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.root.path))
        try await service.confirm(second)
    }

    func testCorruptReceiptIsPreservedWithoutDeletingData() async throws {
        let f = try fixture(); defer { f.cleanup() }
        try FileManager.default.createDirectory(at: f.states, withIntermediateDirectories: true)
        let bytes = Data("broken record".utf8)
        try bytes.write(to: f.marker)
        let calls = Calls(), service = f.service { await calls.increment() }
        do { _ = try await service.prepare(); XCTFail("Corrupt receipt must stop") }
        catch is DecodingError {}
        XCTAssertEqual(try Data(contentsOf: f.marker), bytes)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.root.path))
        let count = await calls.count
        XCTAssertEqual(count, 0)
    }

    func testUnexpectedDirectoryCannotBecomeADeletionTarget() async throws {
        let f = try fixture(); defer { f.cleanup() }
        let calls = Calls()
        let service = V4AccountDeletionService(scope: f.credential.scope, accountRoot: f.container,
            stateRoot: f.states, client: f.client, operation: { await calls.increment() })
        do { _ = try await service.prepare(); XCTFail("Unsafe root") }
        catch V4IntegrationError.configuration {}
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.root.appendingPathComponent("RawAssets/original.jpg").path))
        let count = await calls.count
        XCTAssertEqual(count, 0)
    }
    func testLostSuccessCanBeRecoveredByReceiptWithoutRepeatingDelete() async throws {
        let f = try fixture(); defer { f.cleanup() }
        let service = f.service { throw URLError(.networkConnectionLost) }
        let ticket = try await service.prepare()
        do { try await service.confirm(ticket); XCTFail("Lost reply") } catch is URLError {}
        let bytes = try Data(contentsOf: f.marker)
        let state = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let secret = try XCTUnwrap(state["recoverySecret"] as? String)
        XCTAssertEqual(secret.count, 64)
        let calls = Calls()
        let recovered = V4AccountDeletionService(scope: f.credential.scope, accountRoot: f.root,
            stateRoot: f.states, client: f.client, operation: { await calls.increment() },
            statusOperation: { supplied in supplied == secret })
        let done = try await recovered.recoverUnconfirmedDeletion()
        XCTAssertTrue(done)
        let count = await calls.count
        XCTAssertEqual(count, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.root.path))
        XCTAssertNil(try f.vault.read())
    }
    func testAbsentReceiptNeverClearsLocalDataOrResolvesUncertainDeletion() async throws {
        let f = try fixture(); defer { f.cleanup() }
        let service = f.service { throw URLError(.timedOut) }
        let ticket = try await service.prepare()
        do { try await service.confirm(ticket); XCTFail("Lost reply") } catch is URLError {}
        let recovered = V4AccountDeletionService(scope: f.credential.scope, accountRoot: f.root,
            stateRoot: f.states, client: f.client, statusOperation: { _ in false })
        let done = try await recovered.recoverUnconfirmedDeletion()
        let blocked = try await recovered.blocksLocalWork()
        XCTAssertFalse(done)
        XCTAssertTrue(blocked)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.root.path))
        XCTAssertEqual(try f.vault.read(), f.credential)
    }

}
