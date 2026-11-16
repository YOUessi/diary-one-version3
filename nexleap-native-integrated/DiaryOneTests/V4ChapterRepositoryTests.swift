import XCTest
@testable import DiaryOneInternal

final class V4ChapterRepositoryTests: XCTestCase {
    private func fixture() -> (V4ChapterRepository, V4SavedRevision, V4JobResponse) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let scope = UUID().uuidString, revision = UUID().uuidString, job = UUID().uuidString
        let session = UUID().uuidString, asset = UUID(), manifestHash = String(repeating: "a", count: 64)
        let raw = RawAsset(id: asset, source: .photoLibraryTest, kind: .photo, importedAt: Date(), capturedAt: Date(),
            captureTimeTrust: .importFallback, captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
            localDay: LocalDay(rawValue: "2026-11-01"), durationSeconds: nil, pixelWidth: 768, pixelHeight: 1024,
            fileSizeBytes: 1, contentSHA256: String(repeating: "b", count: 64), selectionOrder: 0, relativeMediaPath: "source.jpg")
        let saved = V4SavedRevision(scope: scope, day: "2026-11-01", revisionID: revision, jobID: job,
            sessionID: session, manifestSHA256: manifestHash, createdAt: Date(), assets: [raw],
            mediaURLs: [asset.uuidString.lowercased(): root.appendingPathComponent("source.jpg")], frameTimesMS: [:], result: nil, status: "pending")
        let aid = asset.uuidString.lowercased()
        let chapter = V4ChapterResult.Chapter(id: "chapter-real", title: "湖边", story: "湖面映着树影。", preview_story: "湖面映着树影。",
            hero_asset_id: aid, hero_frame_id: "frame_\(aid)_00", selected_media: [.init(asset_id: aid, representative_frame_id: "frame_\(aid)_00", start_ms: nil, end_ms: nil)],
            theme_groups: [.init(id: "group-lake", theme_key: "lake", asset_ids: [aid], description: "湖面映着树影。")])
        let result = V4ChapterResult(schema_version: "DIARY_ONE_X02_PRODUCT_PREVIEW_V01", editor_policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08",
            session_id: session, bundle_manifest_sha256: manifestHash, delivery_state: "READY_PRIMARY_COPY", chapters: [chapter])
        let response = V4JobResponse(job_id: job, day_revision_id: revision, status: "succeeded", result: result,
            publish: .init(publish_admit: true, input_bound: true, is_mock_fallback: false, session_id: session, bundle_manifest_sha256: manifestHash))
        return (V4ChapterRepository(root: root, scope: scope), saved, response)
    }
    func testAcceptedResultAppearsInExistingDiaryAndDetailContracts() async throws {
        let (repository, saved, response) = fixture()
        try await repository.save(saved)
        try await repository.accept(response, expected: saved)
        let day = try await repository.day(id: saved.day)
        guard let item = day?.items.first, case let .chapter(chapter) = item,
              let reference = chapter.reference else { return XCTFail("Missing real Chapter") }
        XCTAssertEqual(chapter.title, "湖边")
        let detail = try await repository.detail(for: reference)
        XCTAssertEqual(detail?.media.count, 1)
        XCTAssertEqual(detail?.media.first?.presentationKind, .photo)
    }
    func testRecognizedPlacesSurvivePersistenceAndAppearOnceWithoutCameraLocation() async throws {
        let (repository, saved, response) = fixture()
        let result = try XCTUnwrap(response.result)
        let data = try JSONEncoder().encode(result)
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var chapters = try XCTUnwrap(wire["chapters"] as? [[String: Any]])
        chapters[0]["recognized_places"] = [
            ["id": "sydney-opera-house", "name": "悉尼歌剧院"],
            ["id": "lake", "name": "湖边"]
        ]
        chapters[0]["location_basis"] = "VISUAL_ID"
        chapters[0]["region_id"] = "sydney-opera-house"
        wire["chapters"] = chapters
        let decoded = try JSONDecoder().decode(V4ChapterResult.self, from: JSONSerialization.data(withJSONObject: wire))
        let accepted = V4JobResponse(job_id: response.job_id, day_revision_id: response.day_revision_id,
            status: response.status, result: decoded, publish: response.publish)
        try await repository.accept(accepted, expected: saved)
        let revisions = try await repository.revisions()
        let persisted = try XCTUnwrap(revisions.first?.result?.chapters.first)
        XCTAssertEqual(persisted.region_id, "sydney-opera-house")
        XCTAssertEqual(persisted.location_basis, .visualID)
        XCTAssertEqual(persisted.recognized_places, [
            .init(id: "sydney-opera-house", name: "悉尼歌剧院"), .init(id: "lake", name: "湖边")
        ])
        let day = try await repository.day(id: saved.day)
        guard let item = day?.items.first, case let .chapter(chapter) = item,
              let ref = chapter.reference else { return XCTFail("Missing accepted chapter") }
        XCTAssertEqual(chapter.tags, ["悉尼歌剧院"])
        XCTAssertNil(chapter.locationLabel)
        let detail = try await repository.detail(for: ref)
        XCTAssertEqual(detail?.tags, ["悉尼歌剧院"])
        let legacy = try JSONDecoder().decode(V4ChapterResult.self, from: data)
        XCTAssertNil(legacy.chapters.first?.recognized_places)
        XCTAssertNil(legacy.chapters.first?.location_basis)
        XCTAssertNil(legacy.chapters.first?.region_id)
    }

    func testUnadmittedResultDoesNotReplacePreviouslyAcceptedResult() async throws {
        let (repository, saved, response) = fixture()
        try await repository.accept(response, expected: saved)
        let denied = V4JobResponse(job_id: response.job_id, day_revision_id: response.day_revision_id,
            status: "succeeded", result: response.result, publish: nil)
        do { try await repository.accept(denied, expected: saved); XCTFail("Unadmitted result accepted") } catch {}
        let day = try await repository.day(id: saved.day)
        XCTAssertEqual(day?.items.count, 1)
    }
    func testNewLocalPreparationKeepsSuccessfulChapterAndStaleIntentDoesNotStayPreparing() async throws {
        let (_, saved, response) = fixture()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let intents = root.appendingPathComponent("ImportIntents")
        try FileManager.default.createDirectory(at: intents, withIntermediateDirectories: true)
        let repository = V4ChapterRepository(root: root.appendingPathComponent("Revisions"),
            scope: saved.scope, preparationRoot: intents)
        try await repository.accept(response, expected: saved)
        let file = intents.appendingPathComponent(saved.day + ".json")
        try JSONSerialization.data(withJSONObject: ["scope": saved.scope, "revisionID": UUID().uuidString]).write(to: file)
        let preparing = try await repository.day(id: saved.day)
        XCTAssertEqual(preparing?.presentationState, .readyWhilePreparing)
        XCTAssertEqual(preparing?.items.count, 1)
        try JSONSerialization.data(withJSONObject: ["scope": saved.scope, "revisionID": saved.revisionID]).write(to: file)
        let restored = try await repository.day(id: saved.day)
        XCTAssertEqual(restored?.presentationState, .ready)
        XCTAssertEqual(restored?.items.count, 1)
    }
    func testForeignJobCannotEnterCurrentAccount() async throws {
        let (repository, saved, response) = fixture()
        let foreign = V4JobResponse(job_id: UUID().uuidString, day_revision_id: response.day_revision_id,
            status: "succeeded", result: response.result, publish: response.publish)
        do { try await repository.accept(foreign, expected: saved); XCTFail("Foreign job accepted") } catch {}
        let revisions = try await repository.revisions()
        XCTAssertTrue(revisions.isEmpty)
    }

    func testForeignRepresentativeFrameCannotBeAdmittedAsCurrentPhoto() async throws {
        let (repository, saved, accepted) = fixture()
        let original = accepted.result!.chapters[0]
        let chapter = V4ChapterResult.Chapter(id: original.id, title: original.title, story: original.story,
            preview_story: original.preview_story, hero_asset_id: original.hero_asset_id,
            hero_frame_id: "frame_foreign_00", selected_media: [.init(asset_id: original.hero_asset_id,
                representative_frame_id: "frame_foreign_00", start_ms: nil, end_ms: nil)], theme_groups: original.theme_groups)
        let result = V4ChapterResult(schema_version: accepted.result!.schema_version,
            editor_policy: accepted.result!.editor_policy, session_id: saved.sessionID,
            bundle_manifest_sha256: saved.manifestSHA256, delivery_state: "READY_PRIMARY_COPY", chapters: [chapter])
        let response = V4JobResponse(job_id: saved.jobID, day_revision_id: saved.revisionID,
            status: "succeeded", result: result, publish: accepted.publish)
        do { try await repository.accept(response, expected: saved); XCTFail("Foreign frame accepted") } catch {}
        let revisions = try await repository.revisions()
        XCTAssertTrue(revisions.isEmpty)
    }

    func testThemeDescriptionsVisibleInDetailAreAlsoSearchable() async throws {
        let (repository, saved, accepted) = fixture()
        let original = accepted.result!.chapters[0]
        let chapter = V4ChapterResult.Chapter(id: original.id, title: original.title, story: original.story,
            preview_story: "骑车经过水边栈道。", hero_asset_id: original.hero_asset_id,
            hero_frame_id: original.hero_frame_id, selected_media: original.selected_media,
            theme_groups: [.init(id: "boardwalk", theme_key: "boardwalk", asset_ids: [original.hero_asset_id],
                description: "水边栈道上摆着一张长椅。")])
        let result = V4ChapterResult(schema_version: accepted.result!.schema_version,
            editor_policy: accepted.result!.editor_policy, session_id: saved.sessionID,
            bundle_manifest_sha256: saved.manifestSHA256, delivery_state: "READY_PRIMARY_COPY", chapters: [chapter])
        try await repository.accept(.init(job_id: saved.jobID, day_revision_id: saved.revisionID,
            status: "succeeded", result: result, publish: accepted.publish), expected: saved)
        let source = try await repository.snapshot()
        let request = ChapterSearchRequest(queryID: UUID(), text: "长椅", localeIdentifier: "zh-Hans",
            sourceRevision: source.sourceRevision)
        let response = try await BasicChapterSearchService().search(request, in: source)
        let hits = try ChapterSearchResponseGate.admit(response, for: request, searched: source, current: source)
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.document.reference.revisionID, saved.revisionID)
        XCTAssertEqual(hits.first?.matchedOrigins, [.aiStory])
    }

    func testIdenticalThemeCopyIsNotRepeatedInReadingText() {
        let (_, _, response) = fixture()
        XCTAssertEqual(V4ChapterContent.narrative(response.result!.chapters[0]), "湖面映着树影。")
    }

    func testVideoRepresentativeMustHaveSameSourceAndPersistedDecodedTimestamp() throws {
        let (_, original, response) = fixture()
        let photo = original.assets[0]
        let video = RawAsset(id: photo.id, source: photo.source, kind: .video,
            importedAt: photo.importedAt, capturedAt: photo.capturedAt,
            captureTimeTrust: photo.captureTimeTrust, captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
            localDay: photo.localDay, durationSeconds: 6, pixelWidth: 768, pixelHeight: 1024,
            fileSizeBytes: 1, contentSHA256: photo.contentSHA256, selectionOrder: 0, relativeMediaPath: "source.mov")
        let id = photo.id.uuidString.lowercased(), frame = "frame_\(id)_00"
        let saved = V4SavedRevision(scope: original.scope, day: original.day, revisionID: original.revisionID,
            jobID: original.jobID, sessionID: original.sessionID, manifestSHA256: original.manifestSHA256,
            createdAt: original.createdAt, assets: [video], mediaURLs: original.mediaURLs,
            frameTimesMS: [frame: 1000, "frame_foreign_00": 1000], result: nil, status: "pending")
        func chapter(_ representative: String, start: Int = 0, end: Int = 6000) -> V4ChapterResult.Chapter {
            .init(id: "test", title: "湖边", story: "湖面。", preview_story: nil, hero_asset_id: id,
                hero_frame_id: representative, selected_media: [.init(asset_id: id,
                    representative_frame_id: representative, start_ms: start, end_ms: end)],
                theme_groups: response.result!.chapters[0].theme_groups)
        }
        XCTAssertNoThrow(try V4ResultMediaBinding.validate(chapter(frame), saved: saved))
        XCTAssertThrowsError(try V4ResultMediaBinding.validate(chapter("frame_\(id)_99"), saved: saved))
        XCTAssertThrowsError(try V4ResultMediaBinding.validate(chapter("frame_foreign_00"), saved: saved))
        XCTAssertThrowsError(try V4ResultMediaBinding.validate(chapter(frame, start: 1000, end: 1000), saved: saved))
    }

    func testFailedDiagnosticPayloadTerminatesPollingWithoutDecodingAsChapter() async throws {
        let (repository, saved, _) = fixture()
        let data = try JSONSerialization.data(withJSONObject: [
            "job_id": saved.jobID, "day_revision_id": saved.revisionID, "status": "failed",
            "result": ["delivery_state": "PIPELINE_BLOCKED", "diagnostic": "upstream failed"],
            "publish": ["publish_admit": false, "fail_job": true]
        ])
        let response = try JSONDecoder().decode(V4JobResponse.self, from: data)
        XCTAssertNil(response.result)
        XCTAssertNil(response.publish)
        try await repository.accept(response, expected: saved)
        let revisions = try await repository.revisions()
        XCTAssertEqual(revisions.first?.status, "failed")
    }

    func testMalformedSucceededPayloadIsStillRejected() throws {
        let (_, saved, _) = fixture()
        let data = try JSONSerialization.data(withJSONObject: [
            "job_id": saved.jobID, "day_revision_id": saved.revisionID, "status": "succeeded",
            "result": ["diagnostic": "not a published result"]
        ])
        XCTAssertThrowsError(try JSONDecoder().decode(V4JobResponse.self, from: data))
    }

    func testAhaOnlyDayAppearsAsExistingSmallMemoryInsteadOfEmptyDay() async throws {
        let (repository, saved, accepted) = fixture()
        var result = V4ChapterResult(schema_version: accepted.result!.schema_version,
            editor_policy: accepted.result!.editor_policy, session_id: saved.sessionID,
            bundle_manifest_sha256: saved.manifestSHA256, delivery_state: "READY_PRIMARY_COPY", chapters: [])
        result.ahas = [.init(id: "aha-real", story: "树影落在湖面上。",
            selected_media: [.init(asset_id: saved.assets[0].id.uuidString.lowercased())])]
        let response = V4JobResponse(job_id: saved.jobID, day_revision_id: saved.revisionID,
            status: "succeeded", result: result, publish: accepted.publish)
        try await repository.accept(response, expected: saved)
        let day = try await repository.day(id: saved.day)
        XCTAssertEqual(day?.presentationState, .ready)
        guard let first = day?.items.first, case let .smallMemory(memory) = first else {
            return XCTFail("Real Aha was lost")
        }
        XCTAssertEqual(memory.text, "树影落在湖面上。")
        XCTAssertNotNil(memory.media)
    }

    func testEvidencePathMatchesUploadBoundary() {
        let path = V4EvidenceBuilder.evidencePath(assetID: "asset_7e291b62-99b8-429d-a09c-01c782ebd720", frameIndex: 0)
        XCTAssertEqual(path, "frames/asset_7e291b62-99b8-429d-a09c-01c782ebd720_frame_00.jpg")
        XCTAssertNotNil(path.range(of: #"^frames/[A-Za-z0-9_-]{1,180}\.jpg$"#, options: .regularExpression))
    }

    func testPreviouslySavedChapterResultWithoutAhasRemainsReadable() throws {
        let (_, _, accepted) = fixture()
        let encoded = try JSONEncoder().encode(accepted.result!)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "ahas")
        let restored = try JSONDecoder().decode(V4ChapterResult.self,
            from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(restored.chapters.count, 1)
        XCTAssertTrue(restored.ahas.isEmpty)
    }
    func testAutomaticVideoDetailUsesExistingLiveModelAndRespectsSuspension() async throws {
        let (_, photo, accepted) = fixture()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = photo.assets[0], id = original.id.uuidString.lowercased(), frame = "frame_\(id)_00"
        let video = RawAsset(id: original.id, source: .diaryOneAuto, kind: .video,
            importedAt: original.importedAt, capturedAt: original.capturedAt, captureTimeTrust: .importFallback,
            captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0, localDay: original.localDay,
            durationSeconds: 12, pixelWidth: 768, pixelHeight: 1024, fileSizeBytes: 1,
            contentSHA256: original.contentSHA256, selectionOrder: 0, relativeMediaPath: "original.mp4")
        let chapter = V4ChapterResult.Chapter(id: "automatic", title: "湖边", story: "湖边的路。", preview_story: nil,
            hero_asset_id: id, hero_frame_id: frame,
            selected_media: [.init(asset_id: id, representative_frame_id: frame, start_ms: 1000, end_ms: 4000)],
            theme_groups: [.init(id: "lake", theme_key: "lake", asset_ids: [id], description: "湖边的路。")])
        let result = V4ChapterResult(schema_version: accepted.result!.schema_version,
            editor_policy: accepted.result!.editor_policy, session_id: photo.sessionID,
            bundle_manifest_sha256: photo.manifestSHA256, delivery_state: "READY_PRIMARY_COPY", chapters: [chapter])
        let saved = V4SavedRevision(scope: photo.scope, day: photo.day, revisionID: photo.revisionID, jobID: photo.jobID,
            sessionID: photo.sessionID, manifestSHA256: photo.manifestSHA256, createdAt: photo.createdAt,
            assets: [video], mediaURLs: [id: root.appendingPathComponent("original.mp4")],
            frameTimesMS: [frame: 2000], result: nil, status: "pending")
        let clip = root.appendingPathComponent("synthetic-live.mp4")
        let repository = V4ChapterRepository(root: root.appendingPathComponent("Revisions"), scope: saved.scope,
            liveRenderer: { _, _, start, end in
                XCTAssertEqual(start, 1000); XCTAssertEqual(end, 4000)
                return clip // Model mapping fixture, not a real encoded movie.
            })
        try await repository.accept(.init(job_id: saved.jobID, day_revision_id: saved.revisionID,
            status: "succeeded", result: result, publish: accepted.publish), expected: saved)
        let reference = MemoryReference(dayID: saved.day, resultID: saved.jobID,
            revisionID: saved.revisionID, chapterID: chapter.id)
        let detail = try await repository.detail(for: reference)
        XCTAssertEqual(detail?.media.first?.presentationKind, .live)
        XCTAssertEqual(detail?.media.first?.durationSeconds, 3)
        XCTAssertEqual(detail?.media.first?.url, clip)
        await repository.suspendAndWait()
        do { _ = try await repository.detail(for: reference); XCTFail("Suspended account") }
        catch is CancellationError {}
        await repository.resume()
        let resumed = try await repository.detail(for: reference)
        XCTAssertEqual(resumed?.media.first?.presentationKind, .live)
    }

}
