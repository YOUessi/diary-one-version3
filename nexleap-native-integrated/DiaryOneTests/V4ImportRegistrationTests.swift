import Foundation
import XCTest
@testable import DiaryOneInternal

final class V4ImportRegistrationTests: XCTestCase {
    private func asset(day: String = "2026-11-01") -> RawAsset {
        RawAsset(id: UUID(), source: .photoLibraryTest, kind: .photo, importedAt: Date(), capturedAt: Date(),
            captureTimeTrust: .importFallback, captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
            localDay: LocalDay(rawValue: day), durationSeconds: nil, pixelWidth: 768, pixelHeight: 1024,
            fileSizeBytes: 1, contentSHA256: String(repeating: "a", count: 64), selectionOrder: 0,
            relativeMediaPath: "photo.jpg")
    }
    private func temporaryRoot() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    @MainActor func testBusyRegistrationPreservesNewerSameDayReceiptAcrossRestart() throws {
        let root = temporaryRoot(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("ImportRegistration.json")
        let store = V4ImportRegistration(scope: scope, file: file)
        let first = asset(), second = asset()
        try store.enqueue([first])
        XCTAssertTrue(try store.begin())
        let old = try XCTUnwrap(store.next())
        try store.enqueue([second]) // Arrives while the earlier ticket is being persisted.
        XCTAssertFalse(try store.begin())
        try store.acknowledge(old)
        let current = try XCTUnwrap(store.next())
        XCTAssertNotEqual(current.version, old.version)
        let restored = V4ImportRegistration(scope: scope, file: file)
        try restored.restore()
        XCTAssertEqual(restored.next()?.version, current.version)
        XCTAssertFalse(restored.isDraining)
        XCTAssertTrue(try restored.begin())
        try restored.acknowledge(current)
        restored.finish()
        XCTAssertFalse(restored.hasPending)
    }

    @MainActor func testRepeatedReceiptDoesNotRotateTicketOrCreateAnotherRegistration() throws {
        let root = temporaryRoot(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("ImportRegistration.json"), media = asset()
        let store = V4ImportRegistration(scope: scope, file: file)
        try store.enqueue([media])
        let ticket = try XCTUnwrap(store.next())
        try store.enqueue([media])
        XCTAssertEqual(store.next()?.version, ticket.version)
        try store.acknowledge(ticket)
        let restored = V4ImportRegistration(scope: scope, file: file)
        try restored.enqueue([media])
        XCTAssertFalse(restored.hasPending)
    }

    @MainActor func testDatesDrainIndependentlyAndOldRenewCannotChangeNewTicket() throws {
        let root = temporaryRoot(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: root) }
        let store = V4ImportRegistration(scope: scope, file: root.appendingPathComponent("registration.json"))
        try store.enqueue([asset(day: "2026-11-02"), asset(day: "2026-11-01")])
        let first = try XCTUnwrap(store.next())
        XCTAssertEqual(first.day.rawValue, "2026-11-01")
        try store.renew(first)
        let replacement = try XCTUnwrap(store.next())
        try store.renew(first)
        XCTAssertEqual(store.next()?.version, replacement.version)
        try store.acknowledge(replacement)
        XCTAssertEqual(store.next()?.day.rawValue, "2026-11-02")
    }

    @MainActor func testOtherAccountAndCorruptMarkerAreRejectedWithoutDeletion() throws {
        let root = temporaryRoot(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("registration.json")
        let store = V4ImportRegistration(scope: scope, file: file)
        try store.enqueue([asset()])
        let original = try Data(contentsOf: file)
        XCTAssertThrowsError(try V4ImportRegistration(scope: UUID().uuidString, file: file).restore())
        XCTAssertEqual(try Data(contentsOf: file), original)
        try Data("broken".utf8).write(to: file)
        XCTAssertThrowsError(try V4ImportRegistration(scope: scope, file: file).restore())
        XCTAssertEqual(try Data(contentsOf: file), Data("broken".utf8))
    }

    @MainActor func testFailedMarkerWriteRetainsPendingSignalForRetry() throws {
        let root = temporaryRoot(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let blockedParent = root.appendingPathComponent("blocked")
        try Data().write(to: blockedParent)
        let store = V4ImportRegistration(scope: scope, file: blockedParent.appendingPathComponent("registration.json"))
        XCTAssertThrowsError(try store.enqueue([asset()]))
        XCTAssertTrue(store.hasPending)
        try FileManager.default.removeItem(at: blockedParent)
        XCTAssertTrue(try store.begin())
        XCTAssertTrue(FileManager.default.fileExists(atPath: blockedParent.appendingPathComponent("registration.json").path))
        store.finish()
    }

    @MainActor func testNonexistentCalendarDateDoesNotBecomeAQueuePath() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = V4ImportRegistration(scope: UUID().uuidString, file: root.appendingPathComponent("registration.json"))
        XCTAssertThrowsError(try store.enqueue([asset(day: "2026-02-30")]))
        XCTAssertFalse(store.hasPending)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    @MainActor func testRegistrationReplayKeepsPersistedRevisionAndSession() async throws {
        let scope = UUID().uuidString
        let root = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
        defer { try? FileManager.default.removeItem(at: root) }
        let client = try V4BFFClient(baseURL: XCTUnwrap(URL(string: "https://bff.diary.luxe")),
            vault: .init(account: "test-" + scope))
        let user = V4NativeUser(scope: scope, client: client), media = asset(), revision = UUID().uuidString
        let accepted = try await user.persistRegisteredIntent([media], revisionID: revision)
        XCTAssertTrue(accepted)
        let file = root.appendingPathComponent("ImportIntents/2026-11-01.json")
        let before = try Data(contentsOf: file)
        let replay = try await user.persistRegisteredIntent([media], revisionID: revision)
        XCTAssertTrue(replay)
        XCTAssertEqual(try Data(contentsOf: file), before)
        let changed = try await user.persistRegisteredIntent([media, asset()], revisionID: revision)
        XCTAssertFalse(changed)
        XCTAssertEqual(try Data(contentsOf: file), before)
    }

    @MainActor func testRegistrationReplayOfTerminalJobDoesNotCreateAnotherIntent() async throws {
        for status in ["succeeded", "failed"] {
            let scope = UUID().uuidString
            let root = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
            defer { try? FileManager.default.removeItem(at: root) }
            let client = try V4BFFClient(baseURL: XCTUnwrap(URL(string: "https://bff.diary.luxe")),
                vault: .init(account: "test-" + scope))
            let user = V4NativeUser(scope: scope, client: client), media = asset(), revision = UUID().uuidString
            try await user.repository.save(.init(scope: scope, day: media.localDay.rawValue, revisionID: revision,
                jobID: UUID().uuidString, sessionID: UUID().uuidString, manifestSHA256: String(repeating: "a", count: 64),
                createdAt: Date(), assets: [media], mediaURLs: [:], frameTimesMS: [:], result: nil, status: status))
            let replay = try await user.persistRegisteredIntent([media], revisionID: revision)
            XCTAssertTrue(replay)
            XCTAssertFalse(user.hasIntents)
            let changed = try await user.persistRegisteredIntent([media, asset()], revisionID: revision)
            XCTAssertFalse(changed)
            XCTAssertFalse(user.hasIntents)
        }
    }
}
