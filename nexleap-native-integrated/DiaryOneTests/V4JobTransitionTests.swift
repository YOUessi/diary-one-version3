import Foundation
import XCTest
@testable import DiaryOneInternal

final class V4JobTransitionTests: XCTestCase {
    private func fixture() -> (URL, V4ChapterRepository, V4SavedRevision) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let scope = UUID().uuidString
        let saved = V4SavedRevision(scope: scope, day: "2026-11-09", revisionID: UUID().uuidString,
            jobID: UUID().uuidString, sessionID: UUID().uuidString, manifestSHA256: String(repeating: "a", count: 64),
            createdAt: Date(timeIntervalSince1970: 1000), assets: [], mediaURLs: [:], frameTimesMS: [:], result: nil, status: "pending")
        return (root, V4ChapterRepository(root: root, scope: scope), saved)
    }
    private func reply(_ saved: V4SavedRevision, _ status: String) -> V4JobResponse {
        let result = V4ChapterResult(schema_version: "DIARY_ONE_X02_PRODUCT_PREVIEW_V01",
            editor_policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08", session_id: saved.sessionID,
            bundle_manifest_sha256: saved.manifestSHA256, delivery_state: "NO_GROUNDED_MEMORY", chapters: [])
        return .init(job_id: saved.jobID, day_revision_id: saved.revisionID, status: status,
            result: status == "succeeded" ? result : nil,
            publish: status == "succeeded" ? .init(publish_admit: true, input_bound: true, is_mock_fallback: false,
                session_id: saved.sessionID, bundle_manifest_sha256: saved.manifestSHA256) : nil)
    }
    func testTransitionMatrixNeverReopensTerminalJobs() throws {
        let states = ["pending", "processing", "succeeded", "failed"]
        for current in states {
            for incoming in states {
                let expected = current == "pending" || (current == "processing" && incoming != "pending")
                XCTAssertEqual(try V4JobTransition.shouldApply(current: current, incoming: incoming), expected)
            }
        }
    }
    func testUnknownStatusIsRejectedRatherThanIgnored() {
        XCTAssertThrowsError(try V4JobTransition.shouldApply(current: "succeeded", incoming: "unknown"))
        XCTAssertThrowsError(try V4JobTransition.shouldApply(current: "unknown", incoming: "pending"))
    }
    func testOldSnapshotCannotRegressProcessingToPending() async throws {
        let (root, repository, saved) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        try await repository.save(saved)
        try await repository.accept(reply(saved, "processing"), expected: saved)
        let status = try await repository.accept(reply(saved, "pending"), expected: saved)
        let stored = try await repository.revisions()
        XCTAssertEqual(status, "processing")
        XCTAssertEqual(stored.first?.status, "processing")
    }
    func testLateFailureCannotReplaceSavedSuccess() async throws {
        let (root, repository, saved) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        try await repository.accept(reply(saved, "succeeded"), expected: saved)
        let status = try await repository.accept(reply(saved, "failed"), expected: saved)
        let stored = try await repository.revisions()
        XCTAssertEqual(status, "succeeded")
        XCTAssertEqual(stored.first?.result?.delivery_state, "NO_GROUNDED_MEMORY")
    }
    func testLatePendingCannotMakeSuccessfulDayActiveAgain() async throws {
        let (root, repository, saved) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        try await repository.accept(reply(saved, "succeeded"), expected: saved)
        let status = try await repository.accept(reply(saved, "pending"), expected: saved)
        let accepted = try await repository.acceptedRevisions()
        XCTAssertEqual(status, "succeeded")
        XCTAssertEqual(accepted.first?.jobID, saved.jobID)
    }
    func testLateSuccessCannotReopenFailedJob() async throws {
        let (root, repository, saved) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        try await repository.accept(reply(saved, "failed"), expected: saved)
        let status = try await repository.accept(reply(saved, "succeeded"), expected: saved)
        let stored = try await repository.revisions()
        XCTAssertEqual(status, "failed")
        XCTAssertNil(stored.first?.result)
    }
    func testTerminalJobStillRejectsUnadmittedSuccessfulResponse() async throws {
        let (root, repository, saved) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let valid = reply(saved, "succeeded")
        try await repository.accept(valid, expected: saved)
        let denied = V4JobResponse(job_id: saved.jobID, day_revision_id: saved.revisionID,
            status: "succeeded", result: valid.result, publish: nil)
        do { try await repository.accept(denied, expected: saved); XCTFail("Unadmitted replay") }
        catch V4IntegrationError.invalidResponse {}
        let stored = try await repository.revisions()
        XCTAssertEqual(stored.first?.status, "succeeded")
    }
    func testCallerCannotChangeStoredInputBinding() async throws {
        let (root, repository, saved) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        try await repository.save(saved)
        let changed = V4SavedRevision(scope: saved.scope, day: saved.day, revisionID: saved.revisionID,
            jobID: saved.jobID, sessionID: saved.sessionID, manifestSHA256: saved.manifestSHA256,
            createdAt: saved.createdAt, assets: [], mediaURLs: [:], frameTimesMS: ["foreign": 1000], result: nil, status: "pending")
        do { try await repository.accept(reply(changed, "processing"), expected: changed); XCTFail("Changed input") }
        catch V4IntegrationError.invalidResponse {}
        let stored = try await repository.revisions()
        XCTAssertTrue(stored.first?.frameTimesMS.isEmpty == true)
    }
    func testNewRevisionCanSucceedAfterOldJobFailed() async throws {
        let (root, repository, saved) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        try await repository.accept(reply(saved, "failed"), expected: saved)
        let replacement = V4SavedRevision(scope: saved.scope, day: saved.day, revisionID: UUID().uuidString,
            jobID: UUID().uuidString, sessionID: UUID().uuidString, manifestSHA256: saved.manifestSHA256,
            createdAt: saved.createdAt.addingTimeInterval(1), assets: [], mediaURLs: [:], frameTimesMS: [:], result: nil, status: "pending")
        let status = try await repository.accept(reply(replacement, "succeeded"), expected: replacement)
        let stored = try await repository.revisions()
        XCTAssertEqual(status, "succeeded")
        XCTAssertEqual(stored.count, 2)
        XCTAssertEqual(stored.first?.jobID, replacement.jobID)
    }
    func testLateOldRevisionDoesNotReplaceNewerSameDaySuccess() async throws {
        let (root, repository, saved) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let newer = V4SavedRevision(scope: saved.scope, day: saved.day, revisionID: UUID().uuidString,
            jobID: UUID().uuidString, sessionID: UUID().uuidString, manifestSHA256: saved.manifestSHA256,
            createdAt: saved.createdAt.addingTimeInterval(1), assets: [], mediaURLs: [:], frameTimesMS: [:], result: nil, status: "pending")
        try await repository.save(saved)
        try await repository.accept(reply(newer, "succeeded"), expected: newer)
        try await repository.accept(reply(saved, "succeeded"), expected: saved)
        let accepted = try await repository.acceptedRevisions()
        XCTAssertEqual(accepted.count, 1)
        XCTAssertEqual(accepted.first?.jobID, newer.jobID)
    }
}
