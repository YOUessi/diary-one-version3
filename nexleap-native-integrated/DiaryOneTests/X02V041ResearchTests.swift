import Foundation
import Testing
@testable import DiaryOneInternal

private final class ResearchFixtureBundle: NSObject {}

struct X02V041ResearchTests {
    static let cases = ["visible", "partial_delivery", "all_copy_blocked", "partial_perception_blocked",
                        "all_perception_blocked", "empty", "highlight", "fallback"]

    @Test(arguments: cases)
    func exactHandoffCasesAreAdmittedWithoutBecomingRealDays(_ name: String) throws {
        let (adapter, request, data) = try fixture(name)
        let attempt = try adapter.admit(resultData: data, request: request)
        let expected = ["visible": 2, "partial_delivery": 1, "highlight": 1, "fallback": 1][name] ?? 0
        #expect(attempt.visibleItems.count == expected)
        #expect(attempt.request.manifestData == request.manifestData)
        #expect(attempt.resultData == data)
        if name == "partial_perception_blocked" { #expect(attempt.items.count == 2) }
        if name == "all_copy_blocked" {
            #expect(attempt.semanticState == "HIGHLIGHT_DAY")
            #expect(attempt.deliveryState == "PIPELINE_BLOCKED")
        }
        if name == "empty" { #expect(attempt.semanticState == "EMPTY_DAY") }
    }

    @Test func fullGroupAndDisplaySetAreSeparateAndHeroIsNotArrayPosition() throws {
        let (adapter, request, data) = try fixture("visible")
        let attempt = try adapter.admit(resultData: data, request: request)
        let chapter = try #require(attempt.items.first { $0.kind == "CHAPTER" })
        #expect(chapter.groupedAssetIDs.count == 4)
        #expect(chapter.selectedAssetIDs.count == 3)
        let original = try json(data)
        let chapters = original["chapters"] as! [[String: Any]]
        let selected = chapters[0]["selected_media"] as! [[String: Any]]
        let hero = selected[1]["asset_id"] as! String
        var altered = try changed(data, ["chapters", "0", "hero_asset_id"], hero)
        altered = try changed(altered, ["chapters", "0", "selected_media", "0", "role"], "SUPPORT")
        altered = try changed(altered, ["chapters", "0", "selected_media", "1", "role"], "HERO")
        let updated = try adapter.admit(resultData: altered, request: request)
        #expect(updated.items[0].heroAssetID == UUID(uuidString: hero))
        #expect(updated.items[0].heroAssetID != updated.items[0].selectedAssetIDs.first)
    }

    @Test(arguments: Array(0..<25))
    func resultMutationsAreRejected(_ index: Int) throws {
        let (adapter, request, original) = try fixture("visible")
        _ = try adapter.admit(resultData: original, request: request)
        let dictionary = try json(original)
        let observations = dictionary["observations"] as! [[String: Any]]
        let foreignFrame = (observations.last!["evidence_frame_ids"] as! [String])[0]
        let options: [([String], Any)] = [
            (["schema_version"], "DIARY_ONE_X02_STAGED_PREVIEW_V03"),
            (["storyline_contract_version"], "DIARY_ONE_X02_STORYLINE_V02"),
            (["timeline_date"], "2026-09-04"),
            (["time_reliability", "capture_time_reliable"], true),
            (["session_id"], UUID().uuidString),
            (["bundle_manifest_sha256"], String(repeating: "0", count: 64)),
            (["chapters", "0", "hero_asset_id"], UUID().uuidString),
            (["chapters", "0", "selected_media", "0", "evidence_frame_ids"], ["not-uploaded"]),
            (["chapters", "0", "selected_media", "0", "evidence_frame_ids"], [foreignFrame]),
            (["chapters", "0", "selected_media", "0", "source_asset_id"], observations.last!["source_asset_id"]!),
            (["observations", "1", "id"], observations[0]["id"]!),
            (["observations", "1", "source_asset_id"], observations[0]["source_asset_id"]!),
            (["chapters", "0", "claims", "0", "text"], "Forged fact"),
            (["chapters", "0", "publication_status"], "STAGED_PREVIEW_DIAGNOSTIC_ONLY"),
            (["trace", "asset_count"], true),
            (["trace", "input_bundle_version"], "DIARY_ONE_APP_LIBRARY_BUNDLE_V02"),
            (["selected_memory_outcomes", "0", "media_state"], "S10_MEDIA_BLOCKED"),
            (["selected_memory_outcomes", "0", "memory_id"], UUID().uuidString),
            (["decision_trace", "perception_batching", "unresolved_asset_ids"], ["foreign"]),
            (["chapters", "0", "selected_media", "0", "role"], "SUPPORT"),
            (["decision_trace", "evidence_selection", "selected", "0", "canonical_offset_ms"], 1_500),
            (["decision_trace", "evidence_selection", "selected", "0", "selection_order"], 1),
            (["moments", "0", "source_asset_ids"], [observations.last!["source_asset_id"]!]),
            (["chapters", "0", "moment_ids"], [UUID().uuidString]),
            (["chapters", "0", "evidence_frame_ids"], [foreignFrame])
        ]
        let altered = try changed(original, options[index].0, options[index].1)
        #expect(throws: (any Error).self) { try adapter.admit(resultData: altered, request: request) }
    }

    @Test func diagnosticCannotBePromotedEvenWithNonemptyArrays() throws {
        let (adapter, request, data) = try fixture("partial_perception_blocked")
        _ = try adapter.admit(resultData: data, request: request)
        var altered = try changed(data, ["selected_memory_outcomes", "0", "visibility_state"], "VISIBLE_PREVIEW")
        altered = try changed(altered, ["chapters", "0", "publication_status"], "STAGED_PREVIEW_VALIDATED")
        #expect(throws: (any Error).self) { try adapter.admit(resultData: altered, request: request) }
    }

    @Test(arguments: Array(0..<13))
    func inputMutationsAreRejected(_ index: Int) throws {
        let (adapter, request, _) = try fixture("visible")
        let options: [([String], Any)] = [
            (["bundle_version"], "DIARY_ONE_APP_LIBRARY_BUNDLE_V02"),
            (["assets", "0", "capture_time"], "2026-09-04T00:00:00Z"),
            (["assets", "0", "timeline_offset_ms"], 0),
            (["assets", "0", "sequence_index"], 1),
            (["assets", "0", "sequence_index"], true),
            (["assets", "0", "frames", "0", "window_index"], 1),
            (["assets", "0", "frames", "0", "relative_path"], "../escape.jpg"),
            (["assets", "0", "frames", "0", "relative_path"], "/absolute.jpg"),
            (["assets", "0", "frames", "0", "relative_path"], "evidence/%2e%2e/escape.jpg"),
            (["assets", "0", "frames", "0", "sha256"], "bad-hash"),
            (["assets", "0", "frames", "0", "sample_role"], "WINDOW_EARLY"),
            (["session", "local_day"], "2026-09-04"),
            (["assets", "0", "original_included"], true)
        ]
        let altered = try changed(request.manifestData, options[index].0, options[index].1)
        #expect(throws: (any Error).self) { try adapter.prepareRequest(manifestData: altered, expectedRawAssetIDs: request.rawAssetIDs) }
    }

    @Test func durationProfilesAndClipBoundsAreChecked() throws {
        let adapter = try X02V041ResearchAdapter()
        let data = try resource("duration", "bundle")
        let ids = try rawIDs(data)
        _ = try adapter.prepareRequest(manifestData: data, expectedRawAssetIDs: ids)
        let assets = try json(data)["assets"] as! [[String: Any]]
        #expect(assets.map { ($0["frames"] as! [Any]).count } == [1, 3, 4, 8, 12])
        for (path, value) in [(["assets", "1", "frames", "0", "source_timestamp_ms"], 100_000),
                              (["assets", "2", "frames", "2", "window_index"], 0)] {
            let altered = try changed(data, path, value)
            #expect(throws: (any Error).self) { try adapter.prepareRequest(manifestData: altered, expectedRawAssetIDs: ids) }
        }
    }

    @Test func originalManifestBytesAndLocalIdentityMustMatch() throws {
        let (adapter, request, data) = try fixture("visible")
        #expect(throws: (any Error).self) { try adapter.prepareRequest(manifestData: request.manifestData, expectedRawAssetIDs: []) }
        let withWhitespace = request.manifestData + Data("\n".utf8)
        let changedRequest = try adapter.prepareRequest(manifestData: withWhitespace, expectedRawAssetIDs: request.rawAssetIDs)
        #expect(changedRequest.manifestSHA256 != request.manifestSHA256)
        #expect(throws: (any Error).self) { try adapter.admit(resultData: data, request: changedRequest) }
    }

    @Test func frameByteGateDoesNotReadOrUploadAnything() throws {
        let (adapter, request, _) = try fixture("visible")
        let bytes = Data("Synthetic bytes for hash binding only; not JPEG validity evidence".utf8)
        let changedManifest = try changed(request.manifestData, ["assets", "0", "frames", "0", "sha256"], PinnedResearchSchema.digest(bytes))
        let prepared = try adapter.prepareRequest(manifestData: changedManifest, expectedRawAssetIDs: request.rawAssetIDs)
        let assets = try json(changedManifest)["assets"] as! [[String: Any]]
        let frame = (assets[0]["frames"] as! [[String: Any]])[0]["frame_id"] as! String
        try adapter.verifyFrameBytes(bytes, frameID: frame, request: prepared)
        #expect(throws: (any Error).self) { try adapter.verifyFrameBytes(Data("bad".utf8), frameID: frame, request: prepared) }
        #expect(throws: (any Error).self) { try adapter.verifyFrameBytes(bytes, frameID: "other", request: prepared) }
    }

    @Test func attemptReopensAndAllStatesLeaveLegacyArchiveAndStoryUnchanged() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let archiveRoot = base.appendingPathComponent("LegacyDiary")
        let archive = FileDiaryArchive(rootURL: archiveRoot)
        let date = Date(timeIntervalSince1970: 1_788_400_000), day = LocalDay(rawValue: "2026-09-03")
        let old = DiaryDayResult(id: "old", day: day, revisionID: "r1", pipelineVersion: "legacy", state: .chapterDay,
            moments: [DiaryMoment(id: "old-moment", rawAssetID: UUID(), mediaKind: .photo, mediaReference: "", capturedAt: date)],
            chapters: [DiaryChapter(id: "chapter", title: "Original", story: "Saved story", timeLabel: "Morning",
                tagIDs: [], momentIDs: ["old-moment"], heroMomentID: "old-moment", userNote: nil)], ahas: [], acceptedAt: date)
        try await archive.appendResult(old, completing: DiaryPipelineRun(id: UUID(), day: day, mode: .localInteractionPreview,
            startedAt: date, updatedAt: date, phase: .ready, evidenceBundleID: nil, remoteJobID: nil, resultID: old.id, errorMessage: nil))
        let key = MemoryReference(dayID: day.rawValue, resultID: "old", revisionID: "r1", chapterID: "chapter")
        let notes = FileUserStoryStore(rootURL: base.appendingPathComponent("Notes"))
        _ = try await notes.save("My unchanged note", for: key, expectedVersion: 0)
        let archiveURL = archiveRoot.appendingPathComponent("diary-archive.json")
        let originalBytes = try Data(contentsOf: archiveURL)
        let adapter = try X02V041ResearchAdapter()
        let store = FileResearchAttemptStore(baseURL: base, adapter: adapter)
        for name in Self.cases {
            let (_, request, data) = try fixture(name)
            let attempt = try adapter.admit(resultData: data, request: request)
            try await store.append(attempt)
            try await store.append(attempt)
            let reopened = try await FileResearchAttemptStore(baseURL: base, adapter: adapter).load(id: attempt.id)
            #expect(reopened?.resultData == data)
            #expect(reopened?.request.manifestData == request.manifestData)
        }
        #expect(try Data(contentsOf: archiveURL) == originalBytes)
        #expect(try await archive.snapshot().results == [old])
        #expect(try await notes.load(for: key) == UserStorySnapshot(version: 1, text: "My unchanged note"))
        #expect(try await notes.history(for: key).count == 1)
    }

    @Test func sameRunDifferentBytesAndWriteFailurePreserveFirstAttempt() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let (adapter, request, data) = try fixture("visible")
        let first = try adapter.admit(resultData: data, request: request)
        let second = try adapter.admit(resultData: data + Data("\n".utf8), request: request)
        let store = FileResearchAttemptStore(baseURL: base, adapter: adapter)
        try await store.append(first)
        await #expect(throws: ResearchAdmissionError.conflict) { try await store.append(second) }
        #expect(try await store.load(id: first.id)?.resultData == data)
        let failing = FileResearchAttemptStore(baseURL: base, adapter: adapter) { _, _ in throw ResearchAdmissionError.inaccessible }
        let (_, emptyRequest, emptyData) = try fixture("empty")
        let empty = try adapter.admit(resultData: emptyData, request: emptyRequest)
        await #expect(throws: ResearchAdmissionError.inaccessible) { try await failing.append(empty) }
        #expect(try await store.load(id: empty.id) == nil)
        #expect(try await store.load(id: first.id)?.resultData == data)
    }

    @Test func corruptedRecordIsNotSilentlyReplaced() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let (adapter, request, data) = try fixture("visible")
        let attempt = try adapter.admit(resultData: data, request: request)
        let store = FileResearchAttemptStore(baseURL: base, adapter: adapter)
        try await store.append(attempt)
        let path = base.appendingPathComponent("X02ResearchAttemptsV1/attempt-" + attempt.id + ".json")
        let corrupt = Data("broken record".utf8)
        try corrupt.write(to: path)
        await #expect(throws: (any Error).self) { try await store.load(id: attempt.id) }
        await #expect(throws: (any Error).self) { try await store.append(attempt) }
        #expect(try Data(contentsOf: path) == corrupt)
        await #expect(throws: (any Error).self) { try await store.load(id: "../escape") }
    }

    @Test func concurrentConflictingWritersCannotOverwriteEachOther() async throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let (adapter, request, data) = try fixture("visible")
        let first = try adapter.admit(resultData: data, request: request)
        let second = try adapter.admit(resultData: data + Data("\n".utf8), request: request)
        let successes = await withTaskGroup(of: Bool.self, returning: Int.self) { group in
            for attempt in [first, second] {
                group.addTask {
                    do { try await FileResearchAttemptStore(baseURL: base, adapter: adapter).append(attempt); return true }
                    catch { return false }
                }
            }
            var count = 0
            for await success in group { if success { count += 1 } }
            return count
        }
        #expect(successes == 1)
    }

    private func resource(_ name: String, _ kind: String) throws -> Data {
        let url = try #require(Bundle(for: ResearchFixtureBundle.self).url(forResource: "X02V041_" + name + "_" + kind, withExtension: "json"))
        return try Data(contentsOf: url)
    }
    private func rawIDs(_ data: Data) throws -> Set<UUID> {
        let value = try JSONDecoder().decode(ResearchJSONValue.self, from: data)
        return try Set(value.list("assets").map { try X02V041ResearchAdapter.assetUUID($0.text("asset_id")) })
    }
    private func fixture(_ name: String) throws -> (X02V041ResearchAdapter, ResearchRequestSnapshot, Data) {
        let adapter = try X02V041ResearchAdapter(), manifest = try resource(name, "bundle")
        let request = try adapter.prepareRequest(manifestData: manifest, expectedRawAssetIDs: rawIDs(manifest))
        return (adapter, request, try resource(name, "result"))
    }
    private func json(_ data: Data) throws -> [String: Any] { try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]) }
    private func changed(_ data: Data, _ path: [String], _ value: Any) throws -> Data {
        func replace(_ original: Any, _ components: ArraySlice<String>) -> Any {
            guard let key = components.first else { return value }
            if var array = original as? [Any], let index = Int(key) {
                array[index] = replace(array[index], components.dropFirst()); return array
            }
            var object = original as! [String: Any]
            object[key] = replace(object[key] ?? NSNull(), components.dropFirst()); return object
        }
        return try JSONSerialization.data(withJSONObject: replace(json(data), path[...]), options: [.sortedKeys])
    }
    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("DiaryOne-X02V041-" + UUID().uuidString)
    }
}
