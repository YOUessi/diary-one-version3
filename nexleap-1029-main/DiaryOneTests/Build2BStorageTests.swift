import Foundation
import Testing
@testable import DiaryOneInternal

struct Build2BStorageTests {
    private let reference = MemoryReference(dayID: "2026-09-03", resultID: "result", revisionID: "r1", chapterID: "chapter")

    @Test func identityIncludesEveryFieldAndHasNoSeparatorCollision() {
        let variants = [
            reference,
            MemoryReference(dayID: "2026-09-04", resultID: "result", revisionID: "r1", chapterID: "chapter"),
            MemoryReference(dayID: "2026-09-03", resultID: "other", revisionID: "r1", chapterID: "chapter"),
            MemoryReference(dayID: "2026-09-03", resultID: "result", revisionID: "r2", chapterID: "chapter"),
            MemoryReference(dayID: "2026-09-03", resultID: "result", revisionID: "r1", chapterID: "other"),
            MemoryReference(dayID: "a:b", resultID: "c", revisionID: "d", chapterID: "e"),
            MemoryReference(dayID: "a", resultID: "b:c", revisionID: "d", chapterID: "e")
        ]
        #expect(Set(variants.map(\.id)).count == variants.count)
        #expect(variants.allSatisfy { $0.id.count == 64 && !$0.id.contains("/") })
    }

    @Test func exactTextSurvivesNewStoreAndRemovalRetainsHistory() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileUserStoryStore(rootURL: root)
        #expect(try await store.load(for: reference) == .empty)
        let text = "  A memory\n中文 👨‍👩‍👧‍👦\n" + String(repeating: "Long text. ", count: 800)
        let saved = try await store.save(text, for: reference, expectedVersion: 0)
        #expect(saved == UserStorySnapshot(version: 1, text: text))
        let fresh = FileUserStoryStore(rootURL: root)
        #expect(try await fresh.load(for: reference) == saved)
        #expect(try await fresh.remove(for: reference, expectedVersion: 1) == UserStorySnapshot(version: 2, text: nil))
        #expect(try await store.history(for: reference).map(\.text) == [text, nil])
        #expect(try await FileUserStoryStore(rootURL: root).load(for: reference).text == nil)
        let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(Set(files) == Set([".write-lock", reference.id + ".json"]))
    }

    @Test func blankSaveAndStaleWritesLeaveLastSavedBytesUnchanged() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileUserStoryStore(rootURL: root)
        _ = try await store.save("Original", for: reference, expectedVersion: 0)
        let path = root.appendingPathComponent(reference.id + ".json")
        let original = try Data(contentsOf: path)
        await #expect(throws: UserStoryStoreError.invalidText) {
            _ = try await store.save(" \n\t ", for: reference, expectedVersion: 1)
        }
        await #expect(throws: UserStoryStoreError.conflict) {
            _ = try await store.save("Stale", for: reference, expectedVersion: 0)
        }
        await #expect(throws: UserStoryStoreError.conflict) {
            _ = try await store.remove(for: reference, expectedVersion: 0)
        }
        #expect(try Data(contentsOf: path) == original)
    }

    @Test func failedSaveAndRemovalPreserveSavedRecord() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileUserStoryStore(rootURL: root)
        _ = try await store.save("Original", for: reference, expectedVersion: 0)
        let failed = FileUserStoryStore(rootURL: root) { _, _ in throw UserStoryStoreError.inaccessible }
        await #expect(throws: UserStoryStoreError.inaccessible) {
            _ = try await failed.save("Edited", for: reference, expectedVersion: 1)
        }
        await #expect(throws: UserStoryStoreError.inaccessible) {
            _ = try await failed.remove(for: reference, expectedVersion: 1)
        }
        #expect(try await FileUserStoryStore(rootURL: root).load(for: reference) == UserStorySnapshot(version: 1, text: "Original"))
        #expect(try await store.history(for: reference).count == 1)
    }

    @Test func twoIndependentWritersCannotBothReplaceTheSameRevision() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = FileUserStoryStore(rootURL: root)
        let second = FileUserStoryStore(rootURL: root)
        let key = reference
        let outcomes = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for (store, text) in [(first, "First"), (second, "Second")] {
                group.addTask {
                    do { _ = try await store.save(text, for: key, expectedVersion: 0); return true }
                    catch { return false }
                }
            }
            var values: [Bool] = []
            for await result in group { values.append(result) }
            return values
        }
        #expect(outcomes.filter { $0 }.count == 1)
        #expect(try await first.history(for: reference).count == 1)
    }

    @Test(arguments: [0, 1, 2, 3])
    func corruptOrUnknownRecordsFailClosedWithoutOverwrite(_ variant: Int) async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileUserStoryStore(rootURL: root)
        _ = try await store.save("Original", for: reference, expectedVersion: 0)
        let path = root.appendingPathComponent(reference.id + ".json")
        var data = try Data(contentsOf: path)
        if variant == 0 { data = Data("broken json".utf8) }
        else {
            var record = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            if variant == 1 { record["schemaVersion"] = 100 }
            if variant == 2 { record["revisions"] = [] }
            if variant == 3 {
                var key = try #require(record["reference"] as? [String: Any])
                key["chapterID"] = "another"
                record["reference"] = key
            }
            data = try JSONSerialization.data(withJSONObject: record)
        }
        try data.write(to: path, options: .atomic)
        let expected: UserStoryStoreError = variant == 1 ? .unsupportedSchema : .corrupt
        await #expect(throws: expected) { _ = try await store.load(for: reference) }
        await #expect(throws: expected) { _ = try await store.save("Overwrite", for: reference, expectedVersion: 0) }
        #expect(try Data(contentsOf: path) == data)
    }

    @Test func exactResultMappingAndIndependentNotesDoNotRewriteAIOrRawData() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let archiveRoot = root.appendingPathComponent("archive")
        let rawRoot = root.appendingPathComponent("raw")
        let rawStore = FileRawAssetStore(rootURL: rawRoot)
        let archive = FileDiaryArchive(rootURL: archiveRoot)
        let photo = UUID(), video = UUID(), missing = UUID()
        try await rawStore.prepare()
        let date = ISO8601DateFormatter().date(from: "2026-09-03T01:00:00Z")!
        let assets = [asset(photo, .photo, date, .photoLibraryAsset), asset(video, .video, date, .importFallback)]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let ledgerPath = rawRoot.appendingPathComponent("raw-asset-ledger.json")
        try encoder.encode(RawAssetLedgerSnapshot(schemaVersion: 2, updatedAt: date, assets: assets)).write(to: ledgerPath)
        let moments = [DiaryMoment(id: "old", rawAssetID: photo, mediaKind: .photo, mediaReference: "", capturedAt: date)]
        let selections = [selection(video, "VIDEO"), selection(photo, "PHOTO"), selection(video, "VIDEO"), selection(missing, "VIDEO")]
        for (revision, selected) in [("r1", Optional(selections)), ("r2", Optional([])), ("r3", nil)] {
            let result = result(revision, selected, moments, date)
            try await archive.appendResult(result, completing: DiaryPipelineRun(
                id: UUID(), day: result.day, mode: .localInteractionPreview, startedAt: date,
                updatedAt: date, phase: .ready, evidenceBundleID: nil, remoteJobID: nil,
                resultID: result.id, errorMessage: nil
            ))
        }
        let mapper = ArchiveMemoryDetailRepository(rawAssetStore: rawStore, diaryArchive: archive)
        func key(_ revision: String) -> MemoryReference {
            MemoryReference(dayID: reference.dayID, resultID: revision, revisionID: revision, chapterID: reference.chapterID)
        }
        let detail = try #require(try await mapper.detail(for: key("r1")))
        #expect(detail.title == "r1")
        #expect(detail.media.map(\.id) == [video, photo, missing].map(\.uuidString))
        #expect(detail.media.map(\.kind) == [.originalVideo, .photo, .originalVideo])
        #expect(detail.media[0].captureLabel == nil)
        #expect(detail.media[1].captureLabel == "9:00 AM")
        #expect(detail.media[2].url == nil)
        #expect(detail.media.allSatisfy { !$0.capturedByYou })
        #expect(try await mapper.detail(for: key("r2"))?.media == [])
        #expect(try await mapper.detail(for: key("r3"))?.media.map(\.id) == [photo.uuidString])
        #expect(try await mapper.detail(for: reference) == nil) // Must not fall back to latest.
        let aiPath = archiveRoot.appendingPathComponent("diary-archive.json")
        let aiBytes = try Data(contentsOf: aiPath), rawBytes = try Data(contentsOf: ledgerPath)
        let notes = FileUserStoryStore(rootURL: root.appendingPathComponent("notes"))
        _ = try await notes.save("User text", for: key("r1"), expectedVersion: 0)
        #expect(try await notes.load(for: key("r2")) == .empty)
        _ = try await notes.remove(for: key("r1"), expectedVersion: 1)
        #expect(try Data(contentsOf: aiPath) == aiBytes)
        #expect(try Data(contentsOf: ledgerPath) == rawBytes)
        _ = try await archive.deleteResults(for: LocalDay(rawValue: reference.dayID))
        #expect(try await mapper.detail(for: key("r1")) == nil)
        #expect(try await notes.history(for: key("r1")).first?.text == "User text")
    }

    private func asset(_ id: UUID, _ kind: RawMediaKind, _ date: Date, _ trust: CaptureTimeTrust) -> RawAsset {
        RawAsset(id: id, source: .photoLibraryTest, kind: kind, importedAt: date, capturedAt: date,
                 captureTimeTrust: trust, captureTimeZoneIdentifier: "Etc/UTC", captureUTCOffsetMinutes: 480,
                 localDay: LocalDay(rawValue: reference.dayID), durationSeconds: nil, pixelWidth: nil,
                 pixelHeight: nil, fileSizeBytes: 0, contentSHA256: id.uuidString, selectionOrder: 0,
                 relativeMediaPath: "missing-\(id.uuidString)")
    }
    private func selection(_ id: UUID, _ kind: String) -> DiarySelectedMedia {
        DiarySelectedMedia(rawAssetID: id, sourceAssetID: id.uuidString, observationID: "o",
                           role: "SUPPORT", sourceMediaKind: kind, previewFormat: "ORIGINAL",
                           evidenceFrameIDs: [], qualityScore: 1, motifs: [])
    }
    private func result(_ revision: String, _ selected: [DiarySelectedMedia]?, _ moments: [DiaryMoment], _ date: Date) -> DiaryDayResult {
        DiaryDayResult(id: revision, day: LocalDay(rawValue: reference.dayID), revisionID: revision,
                       pipelineVersion: "test", state: .chapterDay, moments: moments,
                       chapters: [DiaryChapter(id: reference.chapterID, title: revision, story: "Immutable AI",
                                               timeLabel: "Morning", tagIDs: [], momentIDs: ["old"],
                                               heroMomentID: "old", userNote: "Not user-owned input",
                                               selectedMedia: selected)], ahas: [], acceptedAt: date)
    }
    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("DiaryOneTests-Build2B-\(UUID().uuidString)")
    }
}

