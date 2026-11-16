import Foundation
import XCTest
@testable import DiaryOneInternal

final class V4UploadSupersessionTests: XCTestCase {
    private func asset() -> RawAsset {
        RawAsset(id: UUID(), source: .photoLibraryTest, kind: .photo, importedAt: Date(), capturedAt: Date(),
            captureTimeTrust: .importFallback, captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
            localDay: LocalDay(rawValue: "2026-11-01"), durationSeconds: nil, pixelWidth: 768, pixelHeight: 1024,
            fileSizeBytes: 1, contentSHA256: String(repeating: "a", count: 64), selectionOrder: 0, relativeMediaPath: "photo.jpg")
    }
    @MainActor private func fixture() throws -> (V4NativeUser, URL) {
        let scope = UUID().uuidString
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
        let client = try V4BFFClient(baseURL: URL(string: "https://bff.diary.luxe")!, vault: .init(account: "test-" + scope))
        return (V4NativeUser(scope: scope, client: client), base)
    }
    private func draft(scope: String, attempted: Bool?) -> V4PreparedUpload {
        .init(revisionID: UUID().uuidString, sessionID: UUID().uuidString,
            manifestSHA256: String(repeating: "b", count: 64), createdAt: Date(), day: "2026-11-01",
            scope: scope, assets: [asset()], mediaURLs: [:], frameTimesMS: [:], parts: [], submissionAttempted: attempted)
    }

    @MainActor func testUnsentSupersededDraftIsDiscardedWithoutCredentialsOrChangingNewIntent() async throws {
        let (user, base) = try fixture()
        defer { try? FileManager.default.removeItem(at: base) }
        let prepared = draft(scope: user.scope, attempted: false)
        try await user.persist(prepared)
        try await user.persistIntent(prepared.assets + [asset()])
        let intent = base.appendingPathComponent("ImportIntents/2026-11-01.json")
        let before = try Data(contentsOf: intent)
        try await user.dispatchPrepared() // No token: a POST would throw.
        XCTAssertFalse(user.hasPrepared)
        XCTAssertEqual(try Data(contentsOf: intent), before)
    }

    @MainActor func testNewerPausedDayStillSupersedesUnsentOldDraft() async throws {
        let (user, base) = try fixture()
        defer { try? FileManager.default.removeItem(at: base) }
        let prepared = draft(scope: user.scope, attempted: false)
        try await user.persist(prepared)
        try await user.persistIntent(prepared.assets + (0..<240).map { _ in asset() })
        let notice = try await user.prepareNextIntent() // Capacity fails before inference.
        XCTAssertNotNil(notice)
        let blocked = base.appendingPathComponent("ImportIntents/2026-11-01.blocked")
        let before = try Data(contentsOf: blocked)
        try await user.dispatchPrepared()
        XCTAssertFalse(user.hasPrepared)
        XCTAssertEqual(try Data(contentsOf: blocked), before)
    }

    @MainActor func testAttemptedAndLegacyDraftsRemainExactDespiteNewerImport() async throws {
        let states: [Bool?] = [true, nil]
        for state in states {
            let (user, base) = try fixture()
            defer { try? FileManager.default.removeItem(at: base) }
            let prepared = draft(scope: user.scope, attempted: state)
            try await user.persist(prepared)
            try await user.persistIntent(prepared.assets + [asset()])
            let file = base.appendingPathComponent("PreparedUploads/\(prepared.revisionID).json")
            let before = try Data(contentsOf: file)
            do { try await user.dispatchPrepared(); XCTFail("Missing credential should stop submission") }
            catch V4IntegrationError.unauthorized {}
            XCTAssertEqual(try Data(contentsOf: file), before)
            XCTAssertTrue(user.hasIntents)
        }
    }

    @MainActor func testSubmissionBoundaryIsDurableBeforeTransportAndLegacyDecodeIsConservative() async throws {
        let (user, base) = try fixture()
        defer { try? FileManager.default.removeItem(at: base) }
        let prepared = draft(scope: user.scope, attempted: false)
        try await user.persist(prepared)
        do { try await user.dispatchPrepared(); XCTFail("Missing credential should stop submission") }
        catch V4IntegrationError.unauthorized {}
        let file = base.appendingPathComponent("PreparedUploads/\(prepared.revisionID).json")
        let saved = try JSONDecoder().decode(V4PreparedUpload.self, from: Data(contentsOf: file))
        XCTAssertEqual(saved.submissionAttempted, true)
        XCTAssertEqual(saved.revisionID, prepared.revisionID)
        XCTAssertEqual(saved.sessionID, prepared.sessionID)
        XCTAssertEqual(saved.manifestSHA256, prepared.manifestSHA256)
        XCTAssertEqual(saved.parts.map(\.data), prepared.parts.map(\.data))
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        legacy.removeValue(forKey: "submissionAttempted")
        let restored = try JSONDecoder().decode(V4PreparedUpload.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertNil(restored.submissionAttempted)
    }

    @MainActor func testSameRevisionChangedSessionIsReportedWithoutDiscardingEvidence() async throws {
        let (user, base) = try fixture()
        defer { try? FileManager.default.removeItem(at: base) }
        let prepared = draft(scope: user.scope, attempted: false)
        try await user.persist(prepared)
        try await user.persistIntent(prepared.assets, revisionID: prepared.revisionID) // Different session, same ID.
        do { try await user.dispatchPrepared(); XCTFail("Same revision cannot bind a different session") }
        catch V4IntegrationError.invalidResponse {}
        XCTAssertTrue(user.hasPrepared)
        XCTAssertTrue(user.hasIntents)
    }

    @MainActor func testDifferentRevisionWithoutFullInputCoverageCannotDiscardDraft() async throws {
        let (user, base) = try fixture()
        defer { try? FileManager.default.removeItem(at: base) }
        let prepared = draft(scope: user.scope, attempted: false)
        try await user.persist(prepared)
        try await user.persistIntent([asset()]) // Disjoint input, no proof that old media is retained.
        do { try await user.dispatchPrepared(); XCTFail("Missing credential should stop submission") }
        catch V4IntegrationError.unauthorized {}
        XCTAssertTrue(user.hasPrepared)
        XCTAssertTrue(user.hasIntents)
    }
}
