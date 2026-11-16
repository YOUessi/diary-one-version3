import Foundation
import XCTest
@testable import DiaryOneInternal

final class V4JobRecoveryTests: XCTestCase {
    private let scope = UUID().uuidString
    private func revision(_ status: String = "failed", day: String = "2026-11-01", time: Double = 1,
                          owner: String? = nil, revisionID: String = UUID().uuidString) -> V4SavedRevision {
        let session = UUID().uuidString, hash = String(repeating: "a", count: 64)
        let result: V4ChapterResult? = status == "succeeded" ? .init(
            schema_version: "DIARY_ONE_X02_PRODUCT_PREVIEW_V01", editor_policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08",
            session_id: session, bundle_manifest_sha256: hash, delivery_state: "NO_GROUNDED_MEMORY", chapters: []) : nil
        return .init(scope: owner ?? scope, day: day, revisionID: revisionID, jobID: UUID().uuidString,
            sessionID: session, manifestSHA256: hash, createdAt: Date(timeIntervalSince1970: time),
            assets: [], mediaURLs: [:], frameTimesMS: [:], result: result, status: status)
    }
    private func recover(_ revisions: [V4SavedRevision], local: Set<String> = [], excluded: Set<String> = []) throws -> V4SavedRevision? {
        try V4JobRecovery.latestFailure(in: revisions, scope: scope, localPendingDays: local, excludingJobIDs: excluded)
    }
    func testSavedFailureIsOfferedAfterRestartWithoutLivePolling() throws {
        let failed = revision()
        XCTAssertEqual(try recover([failed])?.jobID, failed.jobID)
    }
    func testExistingPendingOrProcessingJobPreventsDuplicateRecovery() throws {
        for status in ["pending", "processing"] {
            XCTAssertNil(try recover([revision(), revision(status, time: 2)]))
        }
    }
    func testNewLocalInputOwnsRecoveryForItsDate() throws {
        let failed = revision()
        XCTAssertNil(try recover([failed], local: [failed.day]))
    }
    func testNewSuccessIncludingNoCuratedContentResolvesOlderFailure() throws {
        XCTAssertNil(try recover([revision(), revision("succeeded", time: 2)]))
    }
    func testOlderSuccessDoesNotHideNewFailure() throws {
        let failed = revision(time: 2)
        XCTAssertEqual(try recover([revision("succeeded"), failed])?.jobID, failed.jobID)
    }
    func testAcknowledgedLatestFailureDoesNotOfferOlderSubsetForSameDate() throws {
        let older = revision(), latest = revision(time: 2), otherDay = revision(day: "2026-10-31", time: 0)
        XCTAssertEqual(try recover([older, latest, otherDay], excluded: [latest.jobID])?.jobID, otherDay.jobID)
    }
    func testAnotherDateActiveJobDoesNotSuppressFailure() throws {
        let failed = revision()
        XCTAssertEqual(try recover([failed, revision("processing", day: "2026-11-02")])?.jobID, failed.jobID)
    }
    func testForeignScopeAndInvalidStatusCannotEnterRecovery() {
        XCTAssertThrowsError(try recover([revision(owner: UUID().uuidString)]))
        XCTAssertThrowsError(try recover([revision("unknown")]))
        XCTAssertThrowsError(try recover([revision(day: "invalid-day")]))
        XCTAssertThrowsError(try recover([revision(day: "2026-02-30")]))
        XCTAssertThrowsError(try recover([revision(day: "2026-2-01")]))
    }
    func testEqualTimestampsHaveDeterministicOrderingWithoutInventedRecency() throws {
        let a = revision(revisionID: "00000000-0000-4000-8000-000000000001")
        let b = revision(revisionID: "00000000-0000-4000-8000-000000000002")
        XCTAssertEqual(try recover([a, b])?.revisionID, a.revisionID)
        XCTAssertEqual(try recover([b, a])?.revisionID, a.revisionID)
    }
    @MainActor func testRecordedIntentLeftoverDoesNotSuppressFailureButNewIntentDoes() async throws {
        let saved = revision()
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
        defer { try? FileManager.default.removeItem(at: base) }
        let client = try V4BFFClient(baseURL: XCTUnwrap(URL(string: "https://example.invalid")),
            vault: .init(account: "failure-recovery-test-" + scope))
        let user = V4NativeUser(scope: scope, client: client)
        try await user.repository.save(saved)
        let intents = base.appendingPathComponent("ImportIntents")
        try FileManager.default.createDirectory(at: intents, withIntermediateDirectories: true)
        let file = intents.appendingPathComponent(saved.day + ".json")
        try JSONSerialization.data(withJSONObject: ["scope": scope, "revisionID": saved.revisionID]).write(to: file)
        let oldMarker = try await user.recoverableFailure(excludingJobIDs: [])
        XCTAssertEqual(oldMarker?.jobID, saved.jobID)
        try JSONSerialization.data(withJSONObject: ["scope": scope, "revisionID": UUID().uuidString]).write(to: file)
        let newMarker = try await user.recoverableFailure(excludingJobIDs: [])
        XCTAssertNil(newMarker)
    }
    @MainActor private func exerciseRetry(staleMarker: Bool, newerFailure: Bool = false) async throws {
        let original = revision(), id = UUID()
        let asset = RawAsset(id: id, source: .photoLibraryTest, kind: .photo,
            importedAt: original.createdAt, capturedAt: original.createdAt,
            captureTimeTrust: .importFallback, captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
            localDay: LocalDay(rawValue: original.day), durationSeconds: nil, pixelWidth: 768, pixelHeight: 1024,
            fileSizeBytes: 1, contentSHA256: String(repeating: "a", count: 64), selectionOrder: 0, relativeMediaPath: "photo.jpg")
        let saved = V4SavedRevision(scope: scope, day: original.day, revisionID: original.revisionID,
            jobID: original.jobID, sessionID: original.sessionID, manifestSHA256: original.manifestSHA256,
            createdAt: original.createdAt, assets: [asset], mediaURLs: [:], frameTimesMS: [:], result: nil, status: "failed")
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
        defer { try? FileManager.default.removeItem(at: base) }
        let client = try V4BFFClient(baseURL: XCTUnwrap(URL(string: "https://example.invalid")),
            vault: .init(account: "retry-marker-test-" + scope))
        let user = V4NativeUser(scope: scope, client: client)
        try await user.repository.save(saved)
        if newerFailure { try await user.repository.save(revision(time: 2)) }
        let intents = base.appendingPathComponent("ImportIntents")
        try FileManager.default.createDirectory(at: intents, withIntermediateDirectories: true)
        let file = intents.appendingPathComponent(saved.day + ".json")
        let markerID = staleMarker ? saved.revisionID : UUID().uuidString
        try JSONSerialization.data(withJSONObject: ["scope": scope, "revisionID": markerID,
            "assets": [], "sessionID": UUID().uuidString]).write(to: file)
        try await user.retryFailedRevision(saved)
        let current = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        if staleMarker && !newerFailure {
            XCTAssertNotEqual(current["revisionID"] as? String, saved.revisionID)
            XCTAssertEqual((current["assets"] as? [[String: Any]])?.count, 1)
        } else { XCTAssertEqual(current["revisionID"] as? String, markerID) }
    }
    @MainActor func testRetryReplacesOnlyAnAlreadyRecordedIntentMarker() async throws {
        try await exerciseRetry(staleMarker: true)
    }
    @MainActor func testRetryPreservesNewUnsubmittedInput() async throws {
        try await exerciseRetry(staleMarker: false)
    }
    @MainActor func testRetryCannotReplaceNewerFailedInputWithOldSubset() async throws {
        try await exerciseRetry(staleMarker: true, newerFailure: true)
    }
}
