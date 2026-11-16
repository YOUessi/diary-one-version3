import Foundation
import Testing
@testable import DiaryOneInternal

struct BasicChapterSearchTests {
    @Test(arguments: [ChapterSearchTextOrigin.title, .aiStory, .yourStory, .tag])
    func eachOriginReturnsExactEvidence(_ origin: ChapterSearchTextOrigin) async throws {
        let text = ChapterSearchText(origin: origin, text: "Synthetic afternoon tea")
        let doc = document(texts: [text])
        let (response, hits) = try await search("TEA", documents: [doc])
        #expect(response.engineVersion == BasicChapterSearchService.engineVersion)
        #expect(response.indexVersion == "no-index-current-snapshot-v1")
        #expect(response.isComplete)
        #expect(hits.map(\.document) == [doc])
        #expect(hits.first?.matchedOrigins == [origin])
        #expect(response.candidates.first?.matches == [.init(origin: origin, contentRevision: text.contentRevision)])
    }

    @Test(arguments: [
        ("TEA", "Tea break", "en", true),
        ("ｔｅａ", "Tea break", "en", true),
        ("河边", "傍晚河边散步", "zh-Hans", true),
        ("散步", "A walk by the river", "zh-Hans", false),
        ("stroll", "A walk by the river", "en", false),
        ("cafe", "Café", "en", false),
        ("café", "Cafe\u{301}", "en", true),
        ("I", "ı", "tr", true),
        ("👨‍👩‍👧‍👦", "Family 👨‍👩‍👧‍👦", "en", true),
        ("tea", "steaming", "en", true)
    ])
    func literalUnicodePolicy(_ sample: (String, String, String, Bool)) async throws {
        let doc = document(texts: [.init(origin: .aiStory, text: sample.1)])
        let (_, hits) = try await search(sample.0, documents: [doc], locale: sample.2)
        #expect(!hits.isEmpty == sample.3)
        #expect(hits.first?.document.texts.first?.text == (sample.3 ? sample.1 : nil))
    }

    @Test func allWhitespaceSeparatedTermsMustMatchOneChapter() async throws {
        let both = document("both", texts: [.init(origin: .title, text: "Tea"), .init(origin: .tag, text: "Cake")])
        let onlyTea = document("tea", texts: [.init(origin: .title, text: "Tea")])
        let onlyCake = document("cake", texts: [.init(origin: .tag, text: "Cake")])
        let (_, hits) = try await search("  cake\n tea\tTEA　", documents: [onlyTea, both, onlyCake])
        #expect(hits.map(\.document) == [both])
        #expect(hits.first?.matchedOrigins == [.title, .tag])
    }

    @Test func fieldsAndTagsAreNotConcatenatedIntoFalseSubstrings() async throws {
        let doc = document(texts: [.init(origin: .tag, text: "rive"), .init(origin: .tag, text: "r")])
        #expect(try await search("river", documents: [doc]).1.isEmpty)
    }

    @Test func repeatedTagsDeduplicateOnlyOriginNotEvidence() async throws {
        let doc = document(texts: [.init(origin: .title, text: "Tea"), .init(origin: .tag, text: "Tea time"),
                                   .init(origin: .tag, text: "Tea time"), .init(origin: .tag, text: "Tea break")])
        let (response, hits) = try await search("tea", documents: [doc])
        #expect(response.candidates.count == 1)
        #expect(response.candidates.first?.matches.count == 4)
        #expect(hits.first?.matchedOrigins == [.title, .tag])
    }

    @Test func sourceOrderIsKeptAndResultsAreNotTruncated() async throws {
        let docs = (0..<70).map { document("chapter-\($0)", texts: [.init(origin: .aiStory, text: "Shared term")]) }
        let (_, hits) = try await search("shared", documents: docs)
        #expect(hits.map(\.document) == docs)
    }

    @Test func longStoryTailRemainsSearchableWithoutChangingTextOrFingerprint() async throws {
        let doc = document(texts: [.init(origin: .yourStory, text: String(repeating: "构造长文 ", count: 10_000) + "尾部标记")])
        let before = doc.token
        let (_, hits) = try await search("尾部标记", documents: [doc])
        #expect(hits.first?.document == doc)
        #expect(hits.first?.document.token == before)
    }

    @Test func emptyLibraryAndNoMatchAreCompleteEmptySuccesses() async throws {
        for docs in [[], [document(texts: [.init(origin: .title, text: "Tea")])]] {
            let (response, hits) = try await search("absent", documents: docs)
            #expect(response.isComplete)
            #expect(hits.isEmpty)
        }
    }

    @Test(arguments: ["", " \n\t　"])
    func blankDirectRequestFailsInsteadOfReturningAllDocuments(_ query: String) async {
        await #expect(throws: BasicChapterSearchError.invalidQuery) { _ = try await search(query, documents: []) }
    }

    @Test func blankLocaleFailsWithoutInventingQueryLanguage() async {
        await #expect(throws: BasicChapterSearchError.invalidLocale) {
            _ = try await search("tea", documents: [], locale: " \n")
        }
    }

    @Test func mismatchedScopeAndDuplicateReferencesFailClosed() async {
        let source = ChapterSearchSourceSnapshot(documents: [])
        let request = ChapterSearchRequest(queryID: UUID(), text: "tea", localeIdentifier: "en", sourceRevision: "wrong")
        await #expect(throws: BasicChapterSearchError.mismatchedScope) {
            _ = try await BasicChapterSearchService().search(request, in: source)
        }
        let doc = document(texts: [.init(origin: .title, text: "Tea")])
        await #expect(throws: BasicChapterSearchError.ambiguousSource) { _ = try await search("tea", documents: [doc, doc]) }
    }

    @Test func tagChangeInvalidatesPriorResponse() async throws {
        let first = ChapterSearchSourceSnapshot(documents: [document(texts: [.init(origin: .tag, text: "Tea")])])
        let changed = ChapterSearchSourceSnapshot(documents: [document(texts: [.init(origin: .tag, text: "Coffee")])])
        let request = ChapterSearchRequest(queryID: UUID(), text: "tea", localeIdentifier: "en", sourceRevision: first.sourceRevision)
        let response = try await BasicChapterSearchService().search(request, in: first)
        #expect(first.sourceRevision != changed.sourceRevision)
        #expect(throws: ChapterSearchAdmissionError.sourceChanged) {
            _ = try ChapterSearchResponseGate.admit(response, for: request, searched: first, current: changed)
        }
    }

    @Test func cancelledTaskDoesNotPublishCompleteSuccess() async {
        let work = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await search("tea", documents: [])
        }
        await #expect(throws: CancellationError.self) { _ = try await work.value }
    }

    private func document(_ id: String = "chapter", texts: [ChapterSearchText]) -> ChapterSearchDocument {
        ChapterSearchDocument(reference: MemoryReference(dayID: "2026-09-03", resultID: "synthetic-result",
                                                         revisionID: "r1", chapterID: id),
                              pipelineVersion: "synthetic-only", recordedMode: .localInteractionPreview,
                              savedStoryVersion: 0, texts: texts)
    }

    private func search(_ query: String, documents: [ChapterSearchDocument], locale: String = "en") async throws
        -> (ChapterSearchResponse, [ChapterSearchHit]) {
        let source = ChapterSearchSourceSnapshot(documents: documents)
        let request = ChapterSearchRequest(queryID: UUID(), text: query, localeIdentifier: locale, sourceRevision: source.sourceRevision)
        let response = try await BasicChapterSearchService().search(request, in: source)
        return (response, try ChapterSearchResponseGate.admit(response, for: request, searched: source, current: source))
    }
}
