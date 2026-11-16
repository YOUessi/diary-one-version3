import XCTest
@testable import DiaryOneInternal

final class V4FeatureAlignmentTests: XCTestCase {
    private func revision(day: String, kind: String = "CYCLING", source: RawAssetSource = .photoLibraryTest) -> V4SavedRevision {
        let assetID = UUID(), revisionID = UUID().uuidString
        let asset = RawAsset(id: assetID, source: source, kind: .photo, importedAt: Date(), capturedAt: Date(),
            captureTimeTrust: .importFallback, captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
            localDay: LocalDay(rawValue: day), durationSeconds: nil, pixelWidth: 768, pixelHeight: 1024,
            fileSizeBytes: 1, contentSHA256: String(repeating: "a", count: 64), selectionOrder: 0, relativeMediaPath: "photo.jpg")
        let aid = assetID.uuidString.lowercased(), fid = "frame_\(aid)_00"
        var chapter = V4ChapterResult.Chapter(id: "chapter-" + revisionID, title: "湖边骑行", story: "沿着湖边骑行。", preview_story: nil,
            hero_asset_id: aid, hero_frame_id: fid,
            selected_media: [.init(asset_id: aid, representative_frame_id: fid, start_ms: nil, end_ms: nil)],
            theme_groups: [.init(id: "lake", theme_key: "lake", asset_ids: [aid], description: "湖边的道路。")])
        chapter.selection_focus = .init(experience_kind: kind, fact_ids: ["fact-real"])
        let session = UUID().uuidString, hash = String(repeating: "b", count: 64)
        let result = V4ChapterResult(schema_version: "DIARY_ONE_X02_PRODUCT_PREVIEW_V01", editor_policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08",
            session_id: session, bundle_manifest_sha256: hash, delivery_state: "READY_PRIMARY_COPY", chapters: [chapter])
        return .init(scope: "test-scope", day: day, revisionID: revisionID, jobID: UUID().uuidString,
            sessionID: session, manifestSHA256: hash, createdAt: Date(), assets: [asset],
            mediaURLs: [aid: URL(fileURLWithPath: "/tmp/" + aid + ".jpg")], frameTimesMS: [:], result: result, status: "succeeded")
    }

    func testImportedLibraryPhotosNeverBecomeManualCaptures() {
        let saved = revision(day: "2026-11-01")
        let memory = V4MemoryRepository.build(revisions: [saved], assets: saved.assets,
            urls: [saved.assets[0].id: saved.mediaURLs.values.first!], chinese: true)
        XCTAssertTrue(memory.capturedByYou.isEmpty)
        XCTAssertTrue(memory.lifestyleSeries.isEmpty)
    }

    func testCrossDateStructuredActivityCarriesExactChapterReferencesWithoutHabitMetrics() {
        let first = revision(day: "2026-11-01"), second = revision(day: "2026-11-02")
        let memory = V4MemoryRepository.build(revisions: [first, second], assets: [], urls: [:], chinese: true)
        XCTAssertEqual(memory.lifestyleSeries.count, 1)
        let series = memory.lifestyleSeries[0]
        XCTAssertTrue(series.hasTraceableEvidence)
        XCTAssertEqual(series.distinctDayCount, 2)
        XCTAssertTrue(series.metrics.isEmpty)
        XCTAssertTrue(series.evidence.allSatisfy { $0.reference != nil })
        XCTAssertEqual(Set(series.evidence.compactMap { $0.reference?.revisionID }), Set([first.revisionID, second.revisionID]))
    }

    func testSameDateOrUnknownActivityCannotManufactureLifestyle() {
        let first = revision(day: "2026-11-01"), second = revision(day: "2026-11-01")
        XCTAssertTrue(V4MemoryRepository.build(revisions: [first, second], assets: [], urls: [:], chinese: true).lifestyleSeries.isEmpty)
        let unknown = revision(day: "2026-11-02", kind: "UNCERTAIN")
        XCTAssertTrue(V4MemoryRepository.build(revisions: [first, unknown], assets: [], urls: [:], chinese: true).lifestyleSeries.isEmpty)
    }

    func testSingleChapterRecapUsesRealFramesAndMatchesThirtySecondCard() throws {
        let result = revision(day: "2026-11-01").result!
        let plan = try XCTUnwrap(V4RecapPlan.make(result))
        XCTAssertEqual(plan.slides.count, 3)
        XCTAssertEqual(plan.slideDuration * Double(plan.slides.count), 30, accuracy: 0.001)
        XCTAssertTrue(plan.slides.allSatisfy { $0.assetID == result.chapters[0].hero_asset_id })
        XCTAssertTrue(plan.slides.allSatisfy { $0.frameID == result.chapters[0].hero_frame_id })
    }

    func testRecapDoesNotSilentlyDropChaptersBeyondServerCapacity() {
        let saved = revision(day: "2026-11-01")
        let empty = V4ChapterResult(schema_version: saved.result!.schema_version, editor_policy: saved.result!.editor_policy,
            session_id: saved.sessionID, bundle_manifest_sha256: saved.manifestSHA256, delivery_state: "NO_GROUNDED_MEMORY", chapters: [])
        XCTAssertNil(V4RecapPlan.make(empty))
        let tooMany = V4ChapterResult(schema_version: empty.schema_version, editor_policy: empty.editor_policy,
            session_id: empty.session_id, bundle_manifest_sha256: empty.bundle_manifest_sha256,
            delivery_state: "READY_PRIMARY_COPY", chapters: (0..<31).map { _ in saved.result!.chapters[0] })
        XCTAssertNil(V4RecapPlan.make(tooMany))
    }

    func testNineToThirtyChaptersKeepEveryHeroAndThirtySecondDuration() throws {
        let saved = revision(day: "2026-11-01")
        for count in [9, 16, 30] {
            var chapters: [V4ChapterResult.Chapter] = []
            for index in 0..<count {
                let aid = saved.result!.chapters[0].hero_asset_id
                chapters.append(.init(id: "chapter-\(index)", title: "湖边", story: "沿湖散步。", preview_story: nil,
                    hero_asset_id: aid, hero_frame_id: "frame_\(aid)_\(index)",
                    selected_media: [], theme_groups: []))
            }
            let result = V4ChapterResult(schema_version: saved.result!.schema_version,
                editor_policy: saved.result!.editor_policy, session_id: saved.sessionID,
                bundle_manifest_sha256: saved.manifestSHA256, delivery_state: "READY_PRIMARY_COPY", chapters: chapters)
            let plan = try XCTUnwrap(V4RecapPlan.make(result))
            XCTAssertEqual(plan.slides.map(\.frameID), chapters.map(\.hero_frame_id))
            XCTAssertEqual(plan.slideDuration * Double(plan.slides.count), 30, accuracy: 0.001)
        }
    }
}
