import Foundation
import Testing
@testable import DiaryOneInternal

struct ChapterSearchSourceTests {
    @Test func sharedSelectionUsesTimestampThenLastAppendIncludingEmptyReplacement() {
        let old = result("old", at: 1)
        let newer = result("newer", at: 2)
        let tiedEmpty = result("empty", at: 2, chapters: [])
        #expect(DiaryResultSelection.latestByDay([newer, old])[old.day]?.id == "newer")
        #expect(DiaryResultSelection.latestByDay([old, newer, tiedEmpty])[old.day]?.id == "empty")
    }

    @Test func emptyArchiveIsEmptyAndNeverInventsDocuments() async throws {
        let f = fixture(); defer { f.clean() }
        #expect(try await f.source.snapshot().documents.isEmpty)
    }

    @Test func currentScopeUsesExactReferencesAndDeterministicDayOrder() async throws {
        let f = fixture(); defer { f.clean() }
        let old = result("old", at: 1)
        let newest = result("new", at: 2)
        let earlierDay = result("earlier", day: "2026-09-02", at: 3)
        for saved in [old, newest, earlierDay] { try await f.append(saved) }
        _ = try await f.notes.save("Old revision only", for: reference(old), expectedVersion: 0)
        let snapshot = try await f.source.snapshot()
        #expect(snapshot.documents.map(\.reference) == [reference(newest), reference(earlierDay)])
        #expect(snapshot.documents.allSatisfy { $0.savedStoryVersion == 0 && $0.texts.count == 2 })
        #expect(try await f.source.currentDocument(for: reference(old)) == nil)
        #expect(try await f.source.snapshot().sourceRevision == snapshot.sourceRevision)
    }

    @Test func savedNoteIsSeparateExactTextAndReadDoesNotRewriteArchives() async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("saved")
        try await f.append(saved)
        let text = "  自己的补记 👨‍👩‍👧‍👦\n" + String(repeating: "Long note. ", count: 1000)
        _ = try await f.notes.save(text, for: reference(saved), expectedVersion: 0)
        let archiveBytes = try Data(contentsOf: f.archiveFile)
        let noteFile = f.notesRoot.appendingPathComponent(reference(saved).id + ".json")
        let noteBytes = try Data(contentsOf: noteFile)
        let document = try #require(try await f.source.snapshot().documents.first)
        #expect(document.texts.map(\.origin) == [.title, .aiStory, .yourStory])
        #expect(document.texts.map(\.text) == ["Title", "AI story", text])
        #expect(document.savedStoryVersion == 1)
        #expect(document.recordedMode == .localInteractionPreview)
        #expect(document.pipelineVersion == "synthetic-test-only")
        #expect(try Data(contentsOf: f.archiveFile) == archiveBytes)
        #expect(try Data(contentsOf: noteFile) == noteBytes)
    }

    @Test func editChangesOnlyNoteFingerprintAndRejectsOldDocument() async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("saved"); try await f.append(saved)
        let key = reference(saved)
        _ = try await f.notes.save("First", for: key, expectedVersion: 0)
        let first = try #require(try await f.source.currentDocument(for: key))
        _ = try await f.notes.save("Second", for: key, expectedVersion: 1)
        let second = try #require(try await f.source.currentDocument(for: key))
        #expect(first.texts.prefix(2) == second.texts.prefix(2))
        #expect(first.texts.prefix(2).map(\.contentRevision) == second.texts.prefix(2).map(\.contentRevision))
        #expect(first.texts.last?.contentRevision != second.texts.last?.contentRevision)
        #expect(try await !f.source.isCurrent(first.token))
        #expect(try await f.source.isCurrent(second.token))
    }

    @Test func removalAndRestartDoNotResurrectHistoricalNoteText() async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("saved"); try await f.append(saved)
        let key = reference(saved)
        let empty = try #require(try await f.source.currentDocument(for: key))
        _ = try await f.notes.save("Removed secret", for: key, expectedVersion: 0)
        let before = try #require(try await f.source.currentDocument(for: key))
        _ = try await f.notes.remove(for: key, expectedVersion: 1)
        let fresh = ArchiveChapterSearchSource(archive: FileDiaryArchive(rootURL: f.archiveRoot),
                                               userStories: FileUserStoryStore(rootURL: f.notesRoot))
        let after = try #require(try await fresh.currentDocument(for: key))
        #expect(after.texts == empty.texts)
        #expect(after.savedStoryVersion == 2)
        #expect(after.token != empty.token)
        #expect(try await !fresh.isCurrent(before.token))
        #expect(try await f.notes.history(for: key).map(\.text) == ["Removed secret", nil])
    }

    @Test func savingSameTextAgainStillInvalidatesPriorSavedVersion() async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("saved"); try await f.append(saved)
        let key = reference(saved)
        _ = try await f.notes.save("Same", for: key, expectedVersion: 0)
        let first = try #require(try await f.source.currentDocument(for: key))
        _ = try await f.notes.save("Same", for: key, expectedVersion: 1)
        let second = try #require(try await f.source.currentDocument(for: key))
        #expect(first.texts == second.texts)
        #expect(first.token != second.token)
    }

    @Test func failedSaveKeepsPreviouslyCurrentDocument() async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("saved"); try await f.append(saved)
        let key = reference(saved)
        _ = try await f.notes.save("Saved", for: key, expectedVersion: 0)
        let before = try #require(try await f.source.currentDocument(for: key))
        let failedStore = FileUserStoryStore(rootURL: f.notesRoot) { _, _ in throw UserStoryStoreError.inaccessible }
        await #expect(throws: UserStoryStoreError.inaccessible) {
            _ = try await failedStore.save("Not saved", for: key, expectedVersion: 1)
        }
        #expect(try await f.source.isCurrent(before.token))
    }

    @Test func replacementAndDayDeletionInvalidatePreviousScopeWithoutNoteMigration() async throws {
        let f = fixture(); defer { f.clean() }
        let first = result("first"); try await f.append(first)
        let token = try #require(try await f.source.snapshot().documents.first).token
        try await f.append(result("replacement", at: 2, chapters: []))
        #expect(try await f.source.snapshot().documents.isEmpty)
        #expect(try await !f.source.isCurrent(token))
        _ = try await f.archive.deleteResults(for: first.day)
        #expect(try await f.source.snapshot().documents.isEmpty)
        #expect(try await !f.source.isCurrent(token))
    }

    @Test func duplicateChapterIdentityFailsClosed() async throws {
        let f = fixture(); defer { f.clean() }
        try await f.append(result("duplicate", chapters: [chapter(), chapter()]))
        await #expect(throws: ChapterSearchSourceError.ambiguousChapterIdentity) { _ = try await f.source.snapshot() }
    }

    @Test func duplicateResultIdentityFailsClosed() async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("duplicate"); try await f.append(saved)
        var snapshot = try await f.archive.snapshot()
        snapshot.results.append(saved)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(snapshot).write(to: f.archiveFile, options: .atomic)
        await #expect(throws: ChapterSearchSourceError.ambiguousResultIdentity) { _ = try await f.source.snapshot() }
    }

    @Test(arguments: ["day", "result", "revision", "chapter"])
    func referenceMustMatchEveryField(_ changed: String) async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("saved"); try await f.append(saved)
        let key = reference(saved)
        let wrong = MemoryReference(dayID: changed == "day" ? "2026-09-02" : key.dayID,
                                    resultID: changed == "result" ? "other" : key.resultID,
                                    revisionID: changed == "revision" ? "other" : key.revisionID,
                                    chapterID: changed == "chapter" ? "other" : key.chapterID)
        #expect(try await f.source.currentDocument(for: wrong) == nil)
    }

    @Test func lateReadCanBeIdentifiedAsStaleAfterAnEdit() async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("saved"); try await f.append(saved)
        let notes = SuspendedSearchStoryStore()
        let source = ArchiveChapterSearchSource(archive: f.archive, userStories: notes)
        let pending = Task { try await source.currentDocument(for: reference(saved)) }
        await notes.waitUntilPaused()
        _ = try await notes.save("Edited while reading", for: reference(saved), expectedVersion: 1)
        await notes.resume()
        let late = try #require(try await pending.value)
        #expect(late.savedStoryVersion == 1)
        #expect(try await !source.isCurrent(late.token))
    }

    @Test func cancellationWhileReadingCannotReturnAPartialSnapshot() async throws {
        let f = fixture(); defer { f.clean() }
        try await f.append(result("saved"))
        let notes = SuspendedSearchStoryStore()
        let source = ArchiveChapterSearchSource(archive: f.archive, userStories: notes)
        let pending = Task { try await source.snapshot() }
        await notes.waitUntilPaused()
        pending.cancel()
        await notes.resume()
        await #expect(throws: CancellationError.self) { _ = try await pending.value }
    }

    @Test func missingRunModeStaysUnknownAndConflictingModesFailClosed() async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("saved")
        var missing = run(saved); missing.resultID = nil
        try await f.archive.appendResult(saved, completing: missing)
        #expect(try await f.source.snapshot().documents.first?.recordedMode == nil)
        try await f.archive.upsertRun(run(saved))
        var other = run(saved, mode: .x02StagedPreview)
        other.phase = .ready
        try await f.archive.upsertRun(other)
        await #expect(throws: ChapterSearchSourceError.ambiguousRunMode) { _ = try await f.source.snapshot() }
    }

    @Test func corruptNoteFailsInsteadOfReturningAnEmptySuccessfulSearch() async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("saved"); try await f.append(saved)
        _ = try await f.notes.save("Saved", for: reference(saved), expectedVersion: 0)
        let noteFile = f.notesRoot.appendingPathComponent(reference(saved).id + ".json")
        try Data("corrupt synthetic fixture".utf8).write(to: noteFile)
        await #expect(throws: UserStoryStoreError.corrupt) { _ = try await f.source.snapshot() }
        #expect(try String(contentsOf: noteFile, encoding: .utf8) == "corrupt synthetic fixture")
    }

    @Test func sourceFingerprintsDistinguishOriginUnicodeBytesAndSeparators() {
        let values = [ChapterSearchText(origin: .aiStory, text: "a:b"),
                      ChapterSearchText(origin: .yourStory, text: "a:b"),
                      ChapterSearchText(origin: .yourStory, text: "a"),
                      ChapterSearchText(origin: .yourStory, text: "é"),
                      ChapterSearchText(origin: .yourStory, text: "e\u{301}")]
        #expect(Set(values.map(\.contentRevision)).count == values.count)
        #expect(values.allSatisfy { $0.contentRevision.count == 64 })
    }

    @Test func injectedStoresRemainIsolatedEvenWithIdenticalChapterIdentity() async throws {
        let a = fixture(); defer { a.clean() }
        let b = fixture(); defer { b.clean() }
        let saved = result("saved")
        try await a.append(saved); try await b.append(saved)
        _ = try await a.notes.save("Only A", for: reference(saved), expectedVersion: 0)
        #expect(try await a.source.snapshot().documents.first?.texts.count == 3)
        #expect(try await b.source.snapshot().documents.first?.texts.count == 2)
    }

    @Test func targetedValidationLoadsOnlyTheRequestedNote() async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("saved", chapters: [chapter("one"), chapter("two")]); try await f.append(saved)
        let notes = SearchReadSpy(snapshot: .empty)
        let source = ArchiveChapterSearchSource(archive: f.archive, userStories: notes)
        _ = try await source.currentDocument(for: reference(saved, chapterID: "two"))
        #expect(await notes.reads == [reference(saved, chapterID: "two")])
    }

    @Test(arguments: [UserStorySnapshot(version: -1, text: nil), UserStorySnapshot(version: 0, text: "unsaved"),
                      UserStorySnapshot(version: 1, text: " \n")])
    func invalidSavedVersionsCannotBecomeSearchText(_ invalid: UserStorySnapshot) async throws {
        let f = fixture(); defer { f.clean() }
        try await f.append(result("saved"))
        let source = ArchiveChapterSearchSource(archive: f.archive, userStories: SearchReadSpy(snapshot: invalid))
        await #expect(throws: ChapterSearchSourceError.invalidSavedStory) { _ = try await source.snapshot() }
    }

    @Test func existingTagLabelsAreSeparateAndUseCurrentDisplayConvention() async throws {
        let f = fixture(); defer { f.clean() }
        try await f.append(result("tags", chapters: [chapter(tags: ["RIVER_WALK", "tea-break", "河边", "tea-break"])]))
        let doc = try #require(try await f.source.snapshot().documents.first)
        #expect(doc.texts.filter { $0.origin == .tag }.map(\.text) == ["River Walk", "Tea Break", "河边", "Tea Break"])
        #expect(doc.texts.prefix(2).map(\.text) == ["Title", "AI story"])
    }

    @MainActor @Test func literalSessionReflectsSavedEditRemovalRestartAndDayDeletion() async throws {
        let f = fixture(); defer { f.clean() }
        let saved = result("literal", chapters: [chapter(tags: ["RIVER_WALK"])])
        try await f.append(saved)
        let key = reference(saved)
        let session = ChapterSearchSession(source: f.source, service: BasicChapterSearchService())
        await session.submit("river", localeIdentifier: "en")
        #expect(session.phase == .results)
        #expect(session.hits.first?.matchedOrigins == [.tag])
        _ = try await f.notes.save("Constructed orchid note", for: key, expectedVersion: 0)
        session.invalidateForSourceChange()
        #expect(session.hits.isEmpty)
        await session.submit("orchid", localeIdentifier: "en")
        #expect(session.hits.first?.matchedOrigins == [.yourStory])
        _ = try await f.notes.save("Constructed cedar note", for: key, expectedVersion: 1)
        session.invalidateForSourceChange()
        await session.submit("orchid", localeIdentifier: "en")
        #expect(session.phase == .noResults)
        await session.submit("cedar", localeIdentifier: "en")
        #expect(session.phase == .results)
        _ = try await f.notes.remove(for: key, expectedVersion: 2)
        session.invalidateForSourceChange()
        #expect(session.phase == .failed(.sourceChanged))
        let restarted = ChapterSearchSession(source: f.source, service: BasicChapterSearchService())
        await restarted.submit("cedar", localeIdentifier: "en")
        #expect(restarted.phase == .noResults)
        await restarted.submit("story", localeIdentifier: "en")
        #expect(restarted.hits.first?.matchedOrigins == [.aiStory])
        await restarted.submit("Legacy", localeIdentifier: "en")
        #expect(restarted.phase == .noResults)
        _ = try await f.archive.deleteResults(for: saved.day)
        restarted.invalidateForSourceChange()
        await restarted.submit("river", localeIdentifier: "en")
        #expect(restarted.phase == .noResults)
    }

    private func fixture() -> SearchFixture { SearchFixture() }
    private func chapter(_ id: String = "chapter", tags: [String] = []) -> DiaryChapter {
        DiaryChapter(id: id, title: "Title", story: "AI story", timeLabel: "", tagIDs: tags,
                     momentIDs: [], heroMomentID: "", userNote: "Legacy value must not leak")
    }
    private func result(_ id: String, day: String = "2026-09-03", at: TimeInterval = 1,
                        chapters: [DiaryChapter]? = nil) -> DiaryDayResult {
        DiaryDayResult(id: id, day: LocalDay(rawValue: day), revisionID: "revision-" + id,
                       pipelineVersion: "synthetic-test-only", state: .chapterDay, moments: [],
                       chapters: chapters ?? [chapter()], ahas: [], acceptedAt: Date(timeIntervalSince1970: at))
    }
    private func reference(_ saved: DiaryDayResult, chapterID: String = "chapter") -> MemoryReference {
        MemoryReference(dayID: saved.day.rawValue, resultID: saved.id, revisionID: saved.revisionID, chapterID: chapterID)
    }
    private func run(_ saved: DiaryDayResult, mode: MemoryPipelineMode = .localInteractionPreview) -> DiaryPipelineRun {
        searchRun(saved, mode: mode)
    }
}

private struct SearchFixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ChapterSearchTests-" + UUID().uuidString)
    var archiveRoot: URL { root.appendingPathComponent("archive") }
    var archiveFile: URL { archiveRoot.appendingPathComponent("diary-archive.json") }
    var notesRoot: URL { root.appendingPathComponent("notes") }
    var archive: FileDiaryArchive { FileDiaryArchive(rootURL: archiveRoot) }
    var notes: FileUserStoryStore { FileUserStoryStore(rootURL: notesRoot) }
    var source: ArchiveChapterSearchSource { ArchiveChapterSearchSource(archive: archive, userStories: notes) }
    func append(_ saved: DiaryDayResult) async throws { try await archive.appendResult(saved, completing: searchRun(saved)) }
    func clean() { try? FileManager.default.removeItem(at: root) }
}

private func searchRun(_ saved: DiaryDayResult, mode: MemoryPipelineMode = .localInteractionPreview) -> DiaryPipelineRun {
    DiaryPipelineRun(id: UUID(), day: saved.day, mode: mode, startedAt: saved.acceptedAt,
                     updatedAt: saved.acceptedAt, phase: .ready, resultID: saved.id)
}

private actor SearchReadSpy: UserStoryStore {
    let snapshot: UserStorySnapshot
    private(set) var reads: [MemoryReference] = []
    init(snapshot: UserStorySnapshot) { self.snapshot = snapshot }
    func load(for reference: MemoryReference) -> UserStorySnapshot { reads.append(reference); return snapshot }
    func save(_ text: String, for reference: MemoryReference, expectedVersion: Int) throws -> UserStorySnapshot {
        throw UserStoryStoreError.inaccessible
    }
    func remove(for reference: MemoryReference, expectedVersion: Int) throws -> UserStorySnapshot {
        throw UserStoryStoreError.inaccessible
    }
}

/// Captures a read before allowing an edit; no wall-clock sleeps or real user data.
private actor SuspendedSearchStoryStore: UserStoryStore {
    private var saved = UserStorySnapshot(version: 1, text: "Initial saved text")
    private var pauseNext = true
    private var paused: CheckedContinuation<Void, Never>?
    private var observer: CheckedContinuation<Void, Never>?
    func load(for reference: MemoryReference) async -> UserStorySnapshot {
        let captured = saved
        if pauseNext {
            pauseNext = false
            await withCheckedContinuation { continuation in
                paused = continuation
                observer?.resume(); observer = nil
            }
        }
        return captured
    }
    func waitUntilPaused() async {
        guard paused == nil else { return }
        await withCheckedContinuation { observer = $0 }
    }
    func resume() { paused?.resume(); paused = nil }
    func save(_ text: String, for reference: MemoryReference, expectedVersion: Int) throws -> UserStorySnapshot {
        guard expectedVersion == saved.version else { throw UserStoryStoreError.conflict }
        saved = UserStorySnapshot(version: saved.version + 1, text: text)
        return saved
    }
    func remove(for reference: MemoryReference, expectedVersion: Int) throws -> UserStorySnapshot {
        guard expectedVersion == saved.version else { throw UserStoryStoreError.conflict }
        saved = UserStorySnapshot(version: saved.version + 1, text: nil)
        return saved
    }
}
