import XCTest
@testable import DiaryOneInternal

final class V4DirectChapterTests: XCTestCase {
    private func localRevision() -> V4SavedRevision {
        let asset = RawAsset(id: UUID(), source: .photoLibraryTest, kind: .video,
            importedAt: Date(), capturedAt: Date(), captureTimeTrust: .importFallback,
            captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0, localDay: LocalDay(rawValue: "2026-11-01"),
            durationSeconds: 10, pixelWidth: 120, pixelHeight: 80, fileSizeBytes: 100,
            contentSHA256: String(repeating: "b", count: 64), selectionOrder: 0, relativeMediaPath: "original.mp4")
        let id = asset.id.uuidString.lowercased()
        return .init(scope: "test", day: "2026-11-01", revisionID: UUID().uuidString, jobID: UUID().uuidString,
            sessionID: UUID().uuidString, manifestSHA256: String(repeating: "a", count: 64), createdAt: Date(),
            assets: [asset], mediaURLs: [id: URL(fileURLWithPath: "/original.mp4")],
            frameTimesMS: ["frame_\(id)_00": 1000, "frame_\(id)_01": 8000], result: nil, status: "pending",
            submissionEditor: .direct, videoDurationsMS: ["asset_" + id: 10000])
    }

    private func wire(_ saved: V4SavedRevision, secondPTS: Int = 8000, end: Int = 10000,
                      duplicate: Bool = false, supportRole: String = "SUPPORT") throws -> V4JobResponse {
        let id = saved.assets[0].id.uuidString.lowercased()
        let selection: (String, Int, String) -> [String: Any] = { frame, pts, role in
            ["asset_id": id, "source_asset_id": "asset_" + id, "representative_frame_id": frame,
             "evidence_frame_ids": [frame], "role": role, "media_kind": "VIDEO",
             "start_ms": 0, "end_ms": end, "focus_pts_ms": pts, "range_basis": "WHOLE_SOURCE_CLIP"]
        }
        let first = "frame_\(id)_00", second = "frame_\(id)_01"
        let chapter: [String: Any] = ["id": UUID().uuidString, "title": "沿岸散步", "story": "临水走过停泊的白色船只。",
            "hero_asset_id": id, "hero_frame_id": second,
            "selected_media": [selection(second, secondPTS, "HERO"),
                               selection(duplicate ? second : first, duplicate ? secondPTS : 1000, supportRole)]]
        let result: [String: Any] = ["schema_version": "DIARY_ONE_DIRECT_VLM_CHAPTER_V01", "editor_policy": "DIRECT_VLM_GLOBAL_EDITOR_V01",
            "session_id": saved.sessionID, "bundle_manifest_sha256": saved.manifestSHA256,
            "delivery_state": "READY_PRIMARY_COPY", "chapters": [chapter], "ahas": []]
        let publish: [String: Any] = ["publish_admit": true, "input_bound": true, "is_mock_fallback": false,
            "session_id": saved.sessionID, "bundle_manifest_sha256": saved.manifestSHA256]
        let response: [String: Any] = ["job_id": saved.jobID, "day_revision_id": saved.revisionID, "status": "succeeded",
            "result": result, "publish": publish]
        return try JSONDecoder().decode(V4JobResponse.self, from: JSONSerialization.data(withJSONObject: response))
    }

    func testDirectWireWithoutThemeGroupsDecodesRepeatedAssetFramesAndExactSourcePTS() async throws {
        let saved = localRevision(), root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let renderer: V4DetailMediaBuilder.LiveRenderer = { _, _, start, end in
            URL(fileURLWithPath: "/test/\(start)-\(end).mp4")
        }
        let repository = V4ChapterRepository(root: root, scope: saved.scope, liveRenderer: renderer)
        let response = try wire(saved)
        try await repository.accept(response, expected: saved)
        let reloaded = V4ChapterRepository(root: root, scope: saved.scope, liveRenderer: renderer)
        let day = try await reloaded.day(id: saved.day)
        guard case let .chapter(card)? = day?.items.first, let ref = card.reference else { return XCTFail("Missing Chapter") }
        XCTAssertEqual(card.heroMedia?.focusTimeMS, 8000)
        let detail = try await reloaded.detail(for: ref)
        let media = try XCTUnwrap(detail?.media), id = saved.assets[0].id.uuidString.lowercased()
        XCTAssertEqual(media.map(\.id), ["frame_\(id)_01", "frame_\(id)_00"])
        XCTAssertEqual(media.map(\.presentationKind), [.live, .live])
        XCTAssertEqual(media.compactMap { $0.url?.lastPathComponent }, ["5000-10000.mp4", "0-5000.mp4"])
        XCTAssertEqual(media.map(\.focusTimeMS), [3000, 1000])
        XCTAssertEqual(media.map(\.aspectRatio), [1.5, 1.5])
        XCTAssertEqual(detail?.aiStory, "临水走过停泊的白色船只。")
        let snapshot = try await reloaded.snapshot()
        XCTAssertEqual(snapshot.documents.first?.pipelineVersion, V4ChapterEditor.direct.rawValue)
    }

    func testWrongFocusDurationRepeatedFrameOrConflictingHeroIsRejected() async throws {
        let saved = localRevision(), root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = V4ChapterRepository(root: root, scope: saved.scope)
        for invalid in try [wire(saved, secondPTS: 7999), wire(saved, end: 9000), wire(saved, duplicate: true), wire(saved, supportRole: "HERO")] {
            do {
                try await repository.accept(invalid, expected: saved)
                XCTFail("Accepted invalid gallery")
            } catch V4IntegrationError.invalidResponse {}
        }
    }

    func testOpaqueFrameIDsFromTheSubmittedManifestBindToTheRightOriginal() throws {
        var saved = localRevision()
        let id = saved.assets[0].id.uuidString.lowercased(), source = "asset_" + id
        var chapter = try XCTUnwrap(wire(saved).result?.chapters.first)
        let fid = "f000"
        let data = try JSONSerialization.data(withJSONObject: ["asset_id": id, "representative_frame_id": fid,
            "start_ms": 0, "end_ms": 10000, "source_asset_id": source, "evidence_frame_ids": [fid],
            "media_kind": "VIDEO", "role": "HERO", "focus_pts_ms": 8000, "range_basis": "WHOLE_SOURCE_CLIP"])
        let media = try JSONDecoder().decode(V4ChapterResult.Chapter.Media.self, from: data)
        chapter = .init(id: chapter.id, title: chapter.title, story: chapter.story, preview_story: nil,
            hero_asset_id: id, hero_frame_id: fid, selected_media: [media], theme_groups: nil)
        saved = .init(scope: saved.scope, day: saved.day, revisionID: saved.revisionID, jobID: saved.jobID,
            sessionID: saved.sessionID, manifestSHA256: saved.manifestSHA256, createdAt: saved.createdAt,
            assets: saved.assets, mediaURLs: saved.mediaURLs, frameTimesMS: [fid: 8000], result: nil, status: "pending",
            submissionEditor: .direct, videoDurationsMS: saved.videoDurationsMS,
            directFrames: [fid: .init(sourceID: source, index: 0, sha256: String(repeating: "c", count: 64))])
        XCTAssertNoThrow(try V4ResultMediaBinding.validate(chapter, saved: saved, editor: .direct))
        saved.directFrames = [:]
        XCTAssertThrowsError(try V4ResultMediaBinding.validate(chapter, saved: saved, editor: .direct))
    }

    func testHealthRecognizesOnlyTheMatchedEditorAndItsActualServerLimits() throws {
        func health(_ revision: String, frames: Int = 250, bytes: Int = 64, schema: String = "DIARY_ONE_DIRECT_VLM_CHAPTER_V01") throws -> V4BackendServices.Health {
            let cap: [String: Any] = ["version": "NATIVE_SINGLE_JOB_V2", "max_assets": 240,
                "max_windows": 320, "max_frames": frames, "max_feature_bytes": 8 * 1024 * 1024, "max_request_bytes": bytes * 1024 * 1024]
            let algo: [String: Any] = ["reachable": true, "modelReady": true, "previewPath": "/x02/v0.4.1/preview",
                "editorPolicy": "DIRECT_VLM_GLOBAL_EDITOR_V01", "schemaVersion": schema, "editorRevision": revision, "uploadCapacity": cap]
            return try JSONDecoder().decode(V4BackendServices.Health.self, from: JSONSerialization.data(withJSONObject:
                ["status":"ok", "upload_capacity":cap, "x02":algo]))
        }
        let direct = try health("DIRECT_VLM_V01")
        XCTAssertEqual(direct.editor, .direct)
        XCTAssertTrue(direct.supportsNativeUploadCapacity)
        XCTAssertFalse(try health("DIRECT_VLM_V01", frames: 249).supportsNativeUploadCapacity)
        XCTAssertFalse(try health("DIRECT_VLM_V01", bytes: 63).supportsNativeUploadCapacity)
        XCTAssertNil(try health("unreleased").editor)
        XCTAssertNil(try health("DIRECT_VLM_V01", schema: "DIARY_ONE_X02_PRODUCT_PREVIEW_V01").editor)
    }
}
