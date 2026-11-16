import Foundation
import XCTest
@testable import DiaryOneInternal

final class V4HistoryAlignmentTests: XCTestCase {
    private let scope = UUID().uuidString
    private var now: Date { LocalDay(rawValue: "2026-11-09").date(in: .current)!.addingTimeInterval(12 * 3600) }
    private func saved(_ day: String, content: String = "chapter") -> V4SavedRevision {
        let aid = UUID(), id = aid.uuidString.lowercased(), session = UUID().uuidString, hash = String(repeating: "a", count: 64)
        let asset = RawAsset(id: aid, source: .photoLibraryTest, kind: .photo, importedAt: now, capturedAt: now,
            captureTimeTrust: .importFallback, captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
            localDay: LocalDay(rawValue: day), durationSeconds: nil, pixelWidth: 768, pixelHeight: 1024,
            fileSizeBytes: 1, contentSHA256: hash, selectionOrder: 0, relativeMediaPath: "photo.jpg")
        let chapter = V4ChapterResult.Chapter(id: "chapter-" + id, title: day, story: "湖边的路。", preview_story: nil,
            hero_asset_id: id, hero_frame_id: "frame_\(id)_00",
            selected_media: [.init(asset_id: id, representative_frame_id: "frame_\(id)_00", start_ms: nil, end_ms: nil)],
            theme_groups: [.init(id: "lake", theme_key: "lake", asset_ids: [id], description: "湖边的路。")])
        var result = V4ChapterResult(schema_version: "DIARY_ONE_X02_PRODUCT_PREVIEW_V01",
            editor_policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08", session_id: session, bundle_manifest_sha256: hash,
            delivery_state: content == "empty" ? "NO_GROUNDED_MEMORY" : "READY_PRIMARY_COPY",
            chapters: content == "chapter" ? [chapter] : [])
        if content == "aha" { result.ahas = [.init(id: "aha-" + id, story: "湖边的路。", selected_media: [.init(asset_id: id)])] }
        return .init(scope: scope, day: day, revisionID: UUID().uuidString, jobID: UUID().uuidString,
            sessionID: session, manifestSHA256: hash, createdAt: now, assets: [asset], mediaURLs: [:],
            frameTimesMS: [:], result: result, status: "succeeded")
    }
    private func fixture() -> (URL, V4ChapterRepository) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return (root, V4ChapterRepository(root: root.appendingPathComponent("Revisions"), scope: scope, fixedNow: now))
    }
    func testTodayAndFutureDoNotConsumeEarlierMemoryPageSlots() async throws {
        let (root, repository) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        for day in ["2026-11-10", "2026-11-09", "2026-11-08", "2026-11-07", "2026-11-06"] {
            try await repository.save(saved(day))
        }
        let first = try await repository.history(before: nil, limit: 2)
        XCTAssertEqual(first.days.map(\.id), ["2026-11-08", "2026-11-07"])
        XCTAssertEqual(first.nextCursor, "2026-11-07")
        let last = try await repository.history(before: first.nextCursor, limit: 2)
        XCTAssertEqual(last.days.map(\.id), ["2026-11-06"])
        XCTAssertNil(last.nextCursor)
        let overview = try await repository.overview()
        XCTAssertEqual(overview.todayID, "2026-11-09")
        XCTAssertNil(overview.calendarActivities["2026-11-10"])
        XCTAssertEqual(overview.calendarActivities["2026-11-09"], .memory)
    }
    func testEmptyPastResultDoesNotBecomeAnEarlierMemoryEntry() async throws {
        let (root, repository) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        try await repository.save(saved("2026-11-08", content: "empty"))
        let page = try await repository.history(before: nil, limit: 2)
        XCTAssertTrue(page.days.isEmpty)
        let day = try await repository.day(id: "2026-11-08")
        XCTAssertEqual(day?.presentationState, .emptyPastDay)
    }
    func testTodayNoContentAndNoInputRemainDistinct() async throws {
        let (root, repository) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let before = try await repository.overview()
        XCTAssertEqual(before.today.presentationState, .noRecordings)
        try await repository.save(saved("2026-11-09", content: "empty"))
        let after = try await repository.overview()
        XCTAssertEqual(after.today.presentationState, .zeroCurated)
        XCTAssertNil(after.calendarActivities["2026-11-09"])
    }
    func testAhaOnlyPastDayIsNotFilteredOut() async throws {
        let (root, repository) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        try await repository.save(saved("2026-11-08", content: "aha"))
        let page = try await repository.history(before: nil, limit: 2)
        XCTAssertEqual(page.days.map(\.id), ["2026-11-08"])
        XCTAssertEqual(page.days.first?.items.count, 1)
    }
    func testEmptyPageRequestDoesNotInventAPage() async throws {
        let (root, repository) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        try await repository.save(saved("2026-11-08"))
        for limit in [0, -1] {
            let page = try await repository.history(before: nil, limit: limit)
            XCTAssertTrue(page.days.isEmpty)
            XCTAssertNil(page.nextCursor)
        }
    }
    func testMalformedHistoryCursorIsNotInterpretedAsADate() async throws {
        let (root, repository) = fixture(); defer { try? FileManager.default.removeItem(at: root) }
        for cursor in ["invalid", "2026-02-30", "2026-2-01"] {
            do { _ = try await repository.history(before: cursor, limit: 2); XCTFail("Invalid cursor") }
            catch V4IntegrationError.invalidResponse {}
        }
    }
    func testPastPreparationRemainsVisibleWithoutClaimingSuccess() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let intents = root.appendingPathComponent("Intents")
        try FileManager.default.createDirectory(at: intents, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: ["scope": scope, "revisionID": UUID().uuidString])
            .write(to: intents.appendingPathComponent("2026-11-08.json"))
        let repository = V4ChapterRepository(root: root.appendingPathComponent("Revisions"), scope: scope,
            preparationRoot: intents, fixedNow: now)
        let page = try await repository.history(before: nil, limit: 2)
        XCTAssertEqual(page.days.map(\.id), ["2026-11-08"])
        XCTAssertEqual(page.days.first?.presentationState, .preparing)
        XCTAssertTrue(page.days.first?.items.isEmpty == true)
    }
}
