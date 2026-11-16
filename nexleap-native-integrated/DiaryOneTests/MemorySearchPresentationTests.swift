import Foundation
import Testing
@testable import DiaryOneInternal

@MainActor
struct MemorySearchPresentationTests {
    @Test func literalResultsKeepCurrentTextReferenceDateTagsAndNoInventedMedia() async {
        let source = PresentationSource()
        let store = makeStore(source)
        store.editQuery("coffee")
        await store.submit(localeIdentifier: "en_US")
        #expect(store.phase == .results)
        #expect(store.rows.count == 1)
        let row = store.rows.first!
        #expect(row.title == "Morning coffee")
        #expect(row.excerpt == "A synthetic café visit.")
        #expect(row.tags == ["Coffee", "Outdoors"])
        #expect(row.dateLabel == "Sep 3, 2026")
        #expect(row.heroMedia == nil)
        #expect(await store.referenceToOpen(row.id) == row.reference)
    }

    @Test(arguments: ["en_US", "zh_CN"])
    func demoSearchAliasesDoNotBecomeVisibleTagsAndRealTextIsUntouched(_ locale: String) async {
        let base = presentationDocument()
        let texts = [ChapterSearchText(origin: .title, text: "City"),
                     ChapterSearchText(origin: .tag, text: "Citywalk"),
                     ChapterSearchText(origin: .tag, text: "城市漫步"),
                     ChapterSearchText(origin: .tag, text: "Street life"),
                     ChapterSearchText(origin: .tag, text: "街头日常")]
        let document = ChapterSearchDocument(reference: base.reference, pipelineVersion: "fixture",
            recordedMode: .localInteractionPreview, savedStoryVersion: 0, texts: texts)
        for demo in [true, false] {
            let source = PresentationSource(documents: [document])
            let store = MemorySearchPresentationStore(source: source, details: CanonicalTagDetails(isDemo: demo))
            store.editQuery("城市漫步")
            await store.submit(localeIdentifier: locale)
            #expect(store.phase == .results)
            let expected = demo
                ? (locale == "zh_CN" ? ["城市漫步", "街头日常"] : ["Citywalk", "Street life"])
                : ["Citywalk", "城市漫步", "Street life", "街头日常"]
            #expect(store.rows.first?.tags == expected)
            #expect(store.rows.first?.document.texts == texts)
        }
    }

    @Test func editingOrBlankInputImmediatelyClearsOldRowsWithoutReadingSource() async {
        let source = PresentationSource()
        let store = makeStore(source)
        store.editQuery("coffee"); await store.submit(localeIdentifier: "en")
        let count = await source.reads
        store.editQuery("another")
        #expect(store.phase == .idle && store.rows.isEmpty)
        #expect(await source.reads == count)
        store.editQuery(" \n "); await store.submit(localeIdentifier: "en")
        #expect(store.phase == .idle && store.rows.isEmpty)
        #expect(await source.reads == count)
    }

    @Test func unchangedReturnHidesThenRestoresRowsAndExactQuery() async {
        let store = makeStore(PresentationSource())
        store.editQuery("  coffee  "); await store.submit(localeIdentifier: "en")
        let original = store.rows
        store.suspend()
        #expect(store.phase == .loading && store.rows.isEmpty)
        #expect(await store.revalidate())
        #expect(store.rows == original && store.query == "  coffee  ")
    }

    @Test(arguments: ["editNote", "removeNote", "deleteChapter", "addChapter", "replaceRevision"])
    func sourceChangesFailClosedOnReturn(_ change: String) async {
        let source = PresentationSource()
        let store = makeStore(source)
        store.editQuery("coffee"); await store.submit(localeIdentifier: "en")
        let oldID = store.rows.first!.id
        switch change {
        case "deleteChapter": await source.replace([])
        case "addChapter": await source.replace([presentationDocument(), presentationDocument(id: "another")])
        case "replaceRevision": await source.replace([presentationDocument(revision: "r2")])
        case "removeNote": await source.replace([presentationDocument(note: nil, noteVersion: 2)])
        default: await source.replace([presentationDocument(note: "Changed", noteVersion: 2)])
        }
        #expect(await store.referenceToOpen(oldID) == nil)
        #expect(store.rows.isEmpty && store.phase == .failed(.sourceChanged))
        #expect(store.query == "coffee")
    }

    @Test func savedNoteOnlyHitCanDisappearAfterRemovalAndExplicitRetry() async {
        let source = PresentationSource()
        let store = makeStore(source)
        store.editQuery("sapphire"); await store.submit(localeIdentifier: "en")
        #expect(store.rows.count == 1)
        await source.replace([presentationDocument(note: nil, noteVersion: 2)])
        store.invalidateForSourceChange()
        #expect(store.phase == .failed(.sourceChanged) && store.rows.isEmpty)
        await store.submit(localeIdentifier: "en")
        #expect(store.phase == .noResults)
    }

    @Test func previouslyEmptyResultsRevalidateAfterNewMatchingChapter() async {
        let source = PresentationSource(documents: [])
        let store = makeStore(source)
        store.editQuery("coffee"); await store.submit(localeIdentifier: "en")
        #expect(store.phase == .noResults)
        store.suspend()
        await source.replace([presentationDocument()])
        #expect(await store.revalidate() == false)
        #expect(store.phase == .failed(.sourceChanged))
        await store.submit(localeIdentifier: "en")
        #expect(store.rows.count == 1)
    }

    @Test func corruptSourceAfterSuccessIsNotZeroResultsAndRetryCanRecover() async {
        let source = PresentationSource()
        let store = makeStore(source)
        store.editQuery("coffee"); await store.submit(localeIdentifier: "en")
        await source.setFailing(true)
        #expect(await store.revalidate() == false)
        #expect(store.phase == .failed(.sourceUnavailable) && store.rows.isEmpty)
        await source.setFailing(false)
        await store.submit(localeIdentifier: "en")
        #expect(store.phase == .results)
    }

    @Test(arguments: ["edit", "invalidate", "suspend", "silentSourceChange"])
    func lateMediaResolutionCannotRestoreObsoleteRows(_ action: String) async {
        let source = PresentationSource()
        let details = SuspendedPresentationDetails()
        let store = MemorySearchPresentationStore(source: source, details: details)
        store.editQuery("coffee")
        let pending = Task { await store.submit(localeIdentifier: "en") }
        await details.waitUntilCalled()
        switch action {
        case "edit": store.editQuery("new query")
        case "invalidate": store.invalidateForSourceChange()
        case "suspend": store.suspend()
        default: await source.replace([])
        }
        await details.finish()
        await pending.value
        #expect(store.rows.isEmpty)
        #expect(store.phase != .results && store.phase != .noResults)
    }

    @Test func unavailableProviderUsesFailureRatherThanEmptyState() async {
        let store = MemorySearchPresentationStore(source: PresentationSource(),
            details: UnavailableMemoryDetailRepository(), service: UnavailableChapterSearchService())
        store.editQuery("coffee"); await store.submit(localeIdentifier: "en")
        #expect(store.phase == .unavailable && store.rows.isEmpty)
    }

    @Test func separateInjectedScopesNeverReuseQueryOrResults() async {
        let one = makeStore(PresentationSource())
        one.editQuery("coffee"); await one.submit(localeIdentifier: "en")
        let two = makeStore(PresentationSource(documents: []))
        #expect(two.query.isEmpty && two.rows.isEmpty && two.phase == .idle)
        let a = ProductDependencies.archiveBacked(storageNamespace: "SyntheticScopeA")
        let b = ProductDependencies.archiveBacked(storageNamespace: "SyntheticScopeB")
        #expect(a.searchScopeID != b.searchScopeID)
        #expect(a.searchScopeID == ProductDependencies.archiveBacked(storageNamespace: "SyntheticScopeA").searchScopeID)
    }

    @Test func leavingDuringTapValidationCannotNavigateAfterDeparture() async {
        let source = PresentationSource()
        let store = makeStore(source)
        store.editQuery("coffee"); await store.submit(localeIdentifier: "en")
        let rowID = store.rows.first!.id
        await source.holdNextRead()
        let tap = Task { await store.referenceToOpen(rowID) }
        await source.waitUntilHeld()
        store.suspend()
        await source.releaseRead()
        #expect(await tap.value == nil)
        #expect(store.rows.isEmpty)
        #expect(await store.revalidate())
        #expect(store.rows.count == 1 && store.query == "coffee")
    }

    @Test func overlappingFreshnessReadsCannotReplaceRowsWithAnEmptyCache() async {
        let source = PresentationSource()
        let store = makeStore(source)
        store.editQuery("coffee"); await store.submit(localeIdentifier: "en")
        await source.holdNextRead()
        let first = Task { await store.revalidate() }
        await source.waitUntilHeld()
        #expect(await store.revalidate())
        await source.releaseRead()
        #expect(await first.value == false)
        #expect(store.rows.count == 1 && store.phase == .results)
    }

    private func makeStore(_ source: PresentationSource) -> MemorySearchPresentationStore {
        MemorySearchPresentationStore(source: source, details: UnavailableMemoryDetailRepository())
    }
}

private func presentationDocument(id: String = "chapter", revision: String = "r1", note: String? = "sapphire", noteVersion: Int = 1) -> ChapterSearchDocument {
    var texts = [ChapterSearchText(origin: .title, text: "Morning coffee"),
        ChapterSearchText(origin: .aiStory, text: "A synthetic café visit."),
        ChapterSearchText(origin: .tag, text: "Coffee"), ChapterSearchText(origin: .tag, text: "Outdoors")]
    if let note { texts.append(ChapterSearchText(origin: .yourStory, text: note)) }
    return ChapterSearchDocument(reference: MemoryReference(dayID: "2026-09-03", resultID: "synthetic", revisionID: revision, chapterID: id),
        pipelineVersion: "synthetic", recordedMode: .localInteractionPreview, savedStoryVersion: noteVersion, texts: texts)
}

private actor PresentationSource: ChapterSearchSource {
    var documents: [ChapterSearchDocument]
    var failing = false
    private(set) var reads = 0
    private var hold = false
    private var held: CheckedContinuation<Void, Never>?
    private var observer: CheckedContinuation<Void, Never>?
    init(documents: [ChapterSearchDocument] = [presentationDocument()]) { self.documents = documents }
    func snapshot() async throws -> ChapterSearchSourceSnapshot {
        reads += 1
        if hold {
            hold = false
            await withCheckedContinuation { continuation in
                held = continuation; observer?.resume(); observer = nil
            }
        }
        if failing { throw UserStoryStoreError.corrupt }
        return ChapterSearchSourceSnapshot(documents: documents)
    }
    func replace(_ value: [ChapterSearchDocument]) { documents = value }
    func setFailing(_ value: Bool) { failing = value }
    func holdNextRead() { hold = true }
    func waitUntilHeld() async {
        if held != nil { return }
        await withCheckedContinuation { observer = $0 }
    }
    func releaseRead() { held?.resume(); held = nil }
}

private actor SuspendedPresentationDetails: MemoryDetailRepository {
    var pending: CheckedContinuation<MemoryDetailVM?, Never>?
    var observer: CheckedContinuation<Void, Never>?
    func detail(for reference: MemoryReference) async -> MemoryDetailVM? {
        await withCheckedContinuation { continuation in
            pending = continuation; observer?.resume(); observer = nil
        }
    }
    func waitUntilCalled() async {
        if pending != nil { return }
        await withCheckedContinuation { observer = $0 }
    }
    func finish() { pending?.resume(returning: nil); pending = nil }
}

private struct CanonicalTagDetails: MemoryDetailRepository {
    let isDemo: Bool
    func detail(for reference: MemoryReference) async throws -> MemoryDetailVM? {
        MemoryDetailVM(reference: reference, title: "City", dateLabel: reference.dayID,
            timeLabel: nil, tags: ["Citywalk", "Street life"], aiStory: "", heroMedia: nil,
            media: [], isDemo: isDemo)
    }
}
