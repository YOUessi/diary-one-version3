import Foundation
import XCTest
@testable import DiaryOneInternal

final class V4RecapSchedulingTests: XCTestCase {
    private actor Recorder {
        private(set) var revisions: [String] = []
        let failing: String?
        let failure: V4IntegrationError
        init(failing: String? = nil, failure: V4IntegrationError = .invalidLocalMedia) {
            self.failing = failing; self.failure = failure
        }
        func record(_ saved: V4SavedRevision) throws {
            revisions.append(saved.revisionID)
            if saved.revisionID == failing { throw failure }
        }
    }
    private func revision(_ number: Int) -> V4SavedRevision {
        let aid = UUID().uuidString.lowercased(), session = UUID().uuidString
        let hash = String(repeating: "a", count: 64), fid = "frame_\(aid)_00"
        let chapter = V4ChapterResult.Chapter(id: "chapter", title: "湖边", story: "沿湖散步。", preview_story: nil,
            hero_asset_id: aid, hero_frame_id: fid,
            selected_media: [.init(asset_id: aid, representative_frame_id: fid, start_ms: nil, end_ms: nil)],
            theme_groups: [.init(id: "lake", theme_key: "lake", asset_ids: [aid], description: "湖边的路。")])
        let result = V4ChapterResult(schema_version: "DIARY_ONE_X02_PRODUCT_PREVIEW_V01",
            editor_policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08", session_id: session,
            bundle_manifest_sha256: hash, delivery_state: "READY_PRIMARY_COPY", chapters: [chapter])
        return .init(scope: "test", day: String(format: "2026-11-%02d", number), revisionID: UUID().uuidString,
            jobID: UUID().uuidString, sessionID: session, manifestSHA256: hash, createdAt: Date(),
            assets: [], mediaURLs: [:], frameTimesMS: [:], result: result, status: "succeeded")
    }
    private func cache(_ saved: V4SavedRevision, at root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let key = PinnedResearchSchema.digest(Data("recap-v1:\(saved.jobID):\(saved.manifestSHA256):30".utf8))
        // Cached scheduling fixture only. This is not an encoded-video test.
        let bytes = Data("synthetic cached artifact".utf8)
        try bytes.write(to: root.appendingPathComponent(key + ".mp4"))
        let receipt: [String: Any] = ["jobID": saved.jobID, "revisionID": saved.revisionID,
            "manifestHash": saved.manifestSHA256, "mediaHash": PinnedResearchSchema.digest(bytes),
            "hasAudio": false, "duration": 30.0, "chapterCount": 1]
        try JSONSerialization.data(withJSONObject: receipt).write(to: root.appendingPathComponent(key + ".json"))
    }
    private func client() throws -> V4BFFClient {
        try V4BFFClient(baseURL: URL(string: "https://bff.diary.luxe")!, vault: .init(account: "test-" + UUID().uuidString))
    }

    func testCachedRecentDatesDoNotStarveOlderMissingRecap() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dates = (1...4).map(revision)
        for saved in dates.prefix(3) { try cache(saved, at: root) }
        let recorder = Recorder()
        let service = V4DailyRecapService(root: root, client: try client(), renderer: { saved, _, _ in try await recorder.record(saved) })
        let changed = try await service.renderMissing(dates)
        let attempted = await recorder.revisions
        XCTAssertTrue(changed)
        XCTAssertEqual(attempted, [dates[3].revisionID])
    }

    func testLocalFailureDoesNotBlockLaterDatesAndAttemptLimitIncludesFailures() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dates = (1...5).map(revision), recorder = Recorder(failing: nil)
        let failures = Recorder(failing: dates[0].revisionID)
        let service = V4DailyRecapService(root: root, client: try client(), renderer: { saved, _, _ in
            try await recorder.record(saved)
            try await failures.record(saved)
        })
        do { _ = try await service.renderMissing(dates); XCTFail("Local failure should remain visible") }
        catch V4IntegrationError.invalidLocalMedia {}
        let attempted = await recorder.revisions
        XCTAssertEqual(attempted, Array(dates.prefix(3)).map(\.revisionID))
    }

    func testAuthorizationFailureStopsBatchImmediately() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dates = (1...4).map(revision), recorder = Recorder(failing: nil)
        let failures = Recorder(failing: dates[0].revisionID, failure: .unauthorized)
        let service = V4DailyRecapService(root: root, client: try client(), renderer: { saved, _, _ in
            try await recorder.record(saved); try await failures.record(saved)
        })
        do { _ = try await service.renderMissing(dates); XCTFail("Unauthorized should stop") }
        catch V4IntegrationError.unauthorized {}
        let attempted = await recorder.revisions
        XCTAssertEqual(attempted, [dates[0].revisionID])
    }

    func testRateLimitPausesEntireServiceAcrossAnotherActivationAndManualRetry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dates = (1...4).map(revision)
        let recorder = Recorder(failing: dates[0].revisionID, failure: .rateLimited(300))
        let service = V4DailyRecapService(root: root, client: try client(), renderer: { saved, _, _ in try await recorder.record(saved) })
        do { _ = try await service.renderMissing(dates); XCTFail("Rate limit should be reported") }
        catch V4IntegrationError.rateLimited(_) {}
        try await service.allowRetry()
        let changed = try await service.renderMissing(Array(dates.dropFirst()))
        let attempted = await recorder.revisions
        XCTAssertFalse(changed)
        XCTAssertEqual(attempted, [dates[0].revisionID])
    }

    func testCancellationStopsLaterRenders() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dates = (1...4).map(revision), recorder = Recorder()
        let service = V4DailyRecapService(root: root, client: try client(), renderer: { saved, _, _ in
            try await recorder.record(saved); throw CancellationError()
        })
        do { _ = try await service.renderMissing(dates); XCTFail("Cancellation should stop") }
        catch is CancellationError {}
        let attempted = await recorder.revisions
        XCTAssertEqual(attempted, [dates[0].revisionID])
    }

    func testServiceRateLimitSurvivesRecreationAndDoesNotDependOnOriginalDate() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dates = (1...3).map(revision)
        let recorder = Recorder(failing: dates[0].revisionID, failure: .rateLimited(300))
        let network = try client()
        let first = V4DailyRecapService(root: root, client: network, renderer: { saved, _, _ in try await recorder.record(saved) })
        do { _ = try await first.renderMissing(dates); XCTFail("Expected rate limit") }
        catch V4IntegrationError.rateLimited(_) {}
        let restored = V4DailyRecapService(root: root, client: network, renderer: { saved, _, _ in try await recorder.record(saved) })
        try await restored.allowRetry()
        let changed = try await restored.renderMissing(Array(dates.dropFirst()))
        let attempted = await recorder.revisions
        XCTAssertFalse(changed)
        XCTAssertEqual(attempted, [dates[0].revisionID])
    }

    func testLocalDateBackoffSurvivesRestartWithoutBlockingAnotherDate() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dates = (1...2).map(revision), network = try client()
        let failures = Recorder(failing: dates[0].revisionID)
        let first = V4DailyRecapService(root: root, client: network, renderer: { saved, _, _ in try await failures.record(saved) })
        do { _ = try await first.renderMissing([dates[0]]); XCTFail("Expected bad local input") }
        catch V4IntegrationError.invalidLocalMedia {}
        let recorder = Recorder()
        let restored = V4DailyRecapService(root: root, client: network, renderer: { saved, _, _ in try await recorder.record(saved) })
        let changed = try await restored.renderMissing(dates)
        let attempted = await recorder.revisions
        XCTAssertTrue(changed)
        XCTAssertEqual(attempted, [dates[1].revisionID])
    }

    func testCorruptBackoffIsPreservedWithoutStartingRender() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("RenderBackoff.json"), bytes = Data("broken".utf8)
        try bytes.write(to: file)
        let recorder = Recorder()
        let service = V4DailyRecapService(root: root, client: try client(), renderer: { saved, _, _ in try await recorder.record(saved) })
        do { _ = try await service.renderMissing([revision(1)]); XCTFail("Corrupt backoff must not be ignored") }
        catch is DecodingError {}
        let attempted = await recorder.revisions
        XCTAssertTrue(attempted.isEmpty)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }
}
