import Foundation
import Testing
@testable import DiaryOneInternal

@MainActor
struct ChapterSearchSessionTests {
    @Test func blankQueryDoesNotReadSourceOrCallProvider() async {
        let source = SearchScopeProbe()
        let session = ChapterSearchSession(source: source)
        await session.submit(" \n\t", localeIdentifier: "en")
        #expect(session.phase == .idle)
        #expect(await source.readCount == 0)
    }

    @Test func emptyLocaleIsNotInventedFromEnglishUI() async {
        let source = SearchScopeProbe()
        let session = ChapterSearchSession(source: source)
        await session.submit("河边散步", localeIdentifier: "")
        #expect(session.phase == .failed(.invalidQuery))
        #expect(session.query == "河边散步")
        #expect(await source.readCount == 0)
    }

    @Test(arguments: [true, false])
    func missingProviderIsUnavailableEvenWhenThereAreNoDocuments(_ empty: Bool) async {
        let source = SearchScopeProbe(documents: empty ? [] : [searchDocument()])
        let session = ChapterSearchSession(source: source)
        await session.submit("My saved memory", localeIdentifier: "en")
        #expect(session.phase == .unavailable)
        #expect(session.hits.isEmpty)
        #expect(session.indexVersion == nil)
    }

    @Test func onlyValidatedSuccessCanProduceNoResults() async {
        let source = SearchScopeProbe()
        let session = ChapterSearchSession(source: source, service: SyntheticImmediateSearchService(candidates: []))
        await session.submit("nothing matched", localeIdentifier: "en")
        #expect(session.phase == .noResults)
        #expect(session.query == "nothing matched")
        #expect(session.engineVersion == "synthetic-not-semantic-v1")
        #expect(await source.readCount == 2)
    }

    @Test func acceptedHitsUseLocalTextAndKeepProviderOrderWithChapterDeduplication() async {
        let one = searchDocument("one", note: "My own text")
        let two = searchDocument("two")
        let candidates = [searchCandidate(two, origins: [.title]), searchCandidate(one, origins: [.yourStory]),
                          searchCandidate(one, origins: [.title, .aiStory])]
        let source = SearchScopeProbe(documents: [one, two])
        let session = ChapterSearchSession(source: source, service: SyntheticImmediateSearchService(candidates: candidates))
        await session.submit("  Search input\n", localeIdentifier: "en-GB")
        #expect(session.phase == .results)
        #expect(session.hits.map(\.document) == [two, one])
        #expect(session.hits.last?.matchedOrigins == [.title, .aiStory, .yourStory])
        #expect(session.query == "  Search input\n")
        #expect(session.localeIdentifier == "en-GB")
    }

    @Test(arguments: [false, true])
    func olderQueryCannotOverwriteNewSuccessEvenWhenProviderIgnoresCancellation(_ failOld: Bool) async {
        let document = searchDocument()
        let source = SearchScopeProbe(documents: [document])
        let provider = SuspendedSearchService()
        let session = ChapterSearchSession(source: source, service: provider)
        let first = Task { await session.submit("first", localeIdentifier: "en") }
        await provider.waitForCalls(1)
        let second = Task { await session.submit("second", localeIdentifier: "en") }
        await provider.waitForCalls(2)
        await provider.succeed(1, candidates: [searchCandidate(document)])
        await second.value
        if failOld { await provider.fail(0, error: SyntheticSearchError.failed) }
        else { await provider.succeed(0, candidates: []) }
        await first.value
        #expect(session.query == "second")
        #expect(session.phase == .results)
        #expect(session.hits.map(\.document) == [document])
        #expect(await provider.requests.map(\.text) == ["first", "second"])
    }

    @Test func explicitCancelPreservesInputButLateResponseCannotRestoreResults() async {
        let provider = SuspendedSearchService()
        let session = ChapterSearchSession(source: SearchScopeProbe(), service: provider)
        let pending = Task { await session.submit("keep input", localeIdentifier: "en") }
        await provider.waitForCalls(1)
        session.cancel()
        #expect(session.phase == .idle)
        #expect(session.query == "keep input")
        await provider.succeed(0, candidates: [searchCandidate(searchDocument())])
        await pending.value
        #expect(session.phase == .idle)
        #expect(session.hits.isEmpty)
    }

    @Test func cancellingCallerCannotPublishTheLateResponse() async {
        let provider = SuspendedSearchService()
        let session = ChapterSearchSession(source: SearchScopeProbe(), service: provider)
        let pending = Task { await session.submit("cancel caller", localeIdentifier: "en") }
        await provider.waitForCalls(1)
        pending.cancel()
        await provider.succeed(0, candidates: [searchCandidate(searchDocument())])
        await pending.value
        #expect(session.phase == .idle)
        #expect(session.hits.isEmpty)
    }

    @Test func sourceInvalidationRemovesAlreadyDisplayedNoteImmediately() async {
        let document = searchDocument(note: "Old saved note")
        let session = ChapterSearchSession(source: SearchScopeProbe(documents: [document]),
            service: SyntheticImmediateSearchService(candidates: [searchCandidate(document, origins: [.yourStory])]))
        await session.submit("old note", localeIdentifier: "en")
        #expect(session.hits.count == 1)
        session.invalidateForSourceChange()
        #expect(session.hits.isEmpty)
        #expect(session.phase == .failed(.sourceChanged))
        #expect(session.query == "old note")
        #expect(session.indexVersion == nil)
    }

    @Test func sourceInvalidationDuringRequestPreventsLateNoteResurrection() async {
        let document = searchDocument(note: "Deleted note")
        let provider = SuspendedSearchService()
        let session = ChapterSearchSession(source: SearchScopeProbe(documents: [document]), service: provider)
        let pending = Task { await session.submit("deleted", localeIdentifier: "en") }
        await provider.waitForCalls(1)
        session.invalidateForSourceChange()
        await provider.succeed(0, candidates: [searchCandidate(document, origins: [.yourStory])])
        await pending.value
        #expect(session.phase == .failed(.sourceChanged))
        #expect(session.hits.isEmpty)
    }

    @Test(arguments: ["edit", "remove", "newChapter", "emptyAnswer"])
    func rereadRejectsScopeChangesEvenWithoutAnInvalidationEvent(_ change: String) async {
        let original = searchDocument(note: "Before")
        let source = SearchScopeProbe(documents: [original])
        let provider = SuspendedSearchService()
        let session = ChapterSearchSession(source: source, service: provider)
        let pending = Task { await session.submit("query", localeIdentifier: "en") }
        await provider.waitForCalls(1)
        switch change {
        case "edit": await source.replace([searchDocument(note: "After", noteVersion: 2)])
        case "remove": await source.replace([searchDocument(noteVersion: 2)])
        default: await source.replace([original, searchDocument("new")])
        }
        await provider.succeed(0, candidates: change == "emptyAnswer" ? [] : [searchCandidate(original)])
        await pending.value
        #expect(session.phase == .failed(.sourceChanged))
        #expect(session.hits.isEmpty)
        #expect(await provider.requests.count == 1) // no automatic model retry
    }

    @Test func storageFailureDoesNotLookLikeMissingProviderOrEmptyResults() async {
        let source = SearchScopeProbe()
        await source.setFailing(true)
        let session = ChapterSearchSession(source: source)
        await session.submit("query", localeIdentifier: "en")
        #expect(session.phase == .failed(.sourceUnavailable))
    }

    @Test func failedFinalReadDoesNotPublishOtherwiseValidResults() async {
        let source = SearchScopeProbe()
        let provider = SuspendedSearchService()
        let session = ChapterSearchSession(source: source, service: provider)
        let pending = Task { await session.submit("query", localeIdentifier: "en") }
        await provider.waitForCalls(1)
        await source.setFailing(true)
        await provider.succeed(0, candidates: [searchCandidate(searchDocument())])
        await pending.value
        #expect(session.phase == .failed(.sourceUnavailable))
        #expect(session.hits.isEmpty)
    }

    @Test(arguments: ["failed", "locale", "unavailable"])
    func providerFailuresPreserveInputAndNeverProduceNoResults(_ kind: String) async {
        let provider = SuspendedSearchService()
        let session = ChapterSearchSession(source: SearchScopeProbe(), service: provider)
        let pending = Task { await session.submit("retry me", localeIdentifier: "zh-Hans") }
        await provider.waitForCalls(1)
        let error: any Error = kind == "failed" ? SyntheticSearchError.failed :
            (kind == "locale" ? ChapterSearchServiceError.unsupportedLocale : ChapterSearchServiceError.unavailable)
        await provider.fail(0, error: error)
        await pending.value
        let expected: ChapterSearchPhase = kind == "failed" ? .failed(.serviceFailed) :
            (kind == "locale" ? .failed(.unsupportedLocale) : .unavailable)
        #expect(session.phase == expected)
        #expect(session.query == "retry me")
        #expect(session.hits.isEmpty)
    }

    @Test(arguments: ["query", "scope", "engine", "index", "partial", "unknown", "stale", "origin", "fingerprint", "noMatch"])
    func invalidResponsesFailAdmission(_ variant: String) throws {
        let document = searchDocument()
        let snapshot = ChapterSearchSourceSnapshot(documents: [document])
        let request = ChapterSearchRequest(queryID: UUID(), text: "query", localeIdentifier: "en", sourceRevision: snapshot.sourceRevision)
        let valid = searchCandidate(document)
        var candidate = valid
        if variant == "unknown" { candidate = searchCandidate(searchDocument("unknown")) }
        if variant == "stale" { candidate = ChapterSearchCandidate(token: ChapterSearchDocumentToken(reference: document.reference, sourceRevision: "old"), matches: valid.matches) }
        if variant == "origin" { candidate = ChapterSearchCandidate(token: valid.token, matches: [ChapterSearchTextMatch(origin: .yourStory, contentRevision: valid.matches[0].contentRevision)]) }
        if variant == "fingerprint" { candidate = ChapterSearchCandidate(token: valid.token, matches: [ChapterSearchTextMatch(origin: .title, contentRevision: "old")]) }
        if variant == "noMatch" { candidate = ChapterSearchCandidate(token: valid.token, matches: []) }
        let response = ChapterSearchResponse(queryID: variant == "query" ? UUID() : request.queryID,
            sourceRevision: variant == "scope" ? "wrong" : snapshot.sourceRevision,
            engineVersion: variant == "engine" ? " " : "synthetic", indexVersion: variant == "index" ? "" : "test-v1",
            isComplete: variant != "partial", candidates: [candidate])
        #expect(throws: ChapterSearchAdmissionError.self) {
            _ = try ChapterSearchResponseGate.admit(response, for: request, searched: snapshot, current: snapshot)
        }
    }

    @Test func duplicateSourceIdentitiesFailClosedWithoutDictionaryCrash() {
        let document = searchDocument()
        let snapshot = ChapterSearchSourceSnapshot(documents: [document, document])
        let request = ChapterSearchRequest(queryID: UUID(), text: "query", localeIdentifier: "en", sourceRevision: snapshot.sourceRevision)
        let response = ChapterSearchResponse(queryID: request.queryID, sourceRevision: snapshot.sourceRevision,
            engineVersion: "synthetic", indexVersion: "test-v1", isComplete: true, candidates: [])
        #expect(throws: ChapterSearchAdmissionError.invalidIdentity) {
            _ = try ChapterSearchResponseGate.admit(response, for: request, searched: snapshot, current: snapshot)
        }
    }

    @Test func invalidResponseClearsOldResultsWithoutExposingProviderText() async {
        let document = searchDocument()
        let provider = SuspendedSearchService()
        let session = ChapterSearchSession(source: SearchScopeProbe(), service: provider)
        let first = Task { await session.submit("first", localeIdentifier: "en") }
        await provider.waitForCalls(1)
        await provider.succeed(0, candidates: [searchCandidate(document)])
        await first.value
        #expect(session.hits.count == 1)
        let second = Task { await session.submit("second", localeIdentifier: "en") }
        await provider.waitForCalls(2)
        #expect(session.hits.isEmpty)
        await provider.succeed(1, candidates: [searchCandidate(searchDocument("unknown"))])
        await second.value
        #expect(session.phase == .failed(.invalidResponse))
        #expect(session.hits.isEmpty)
    }
}

private func searchDocument(_ id: String = "chapter", note: String? = nil, noteVersion: Int? = nil) -> ChapterSearchDocument {
    var texts = [ChapterSearchText(origin: .title, text: "Synthetic " + id), ChapterSearchText(origin: .aiStory, text: "Constructed text, not user data.")]
    if let note { texts.append(ChapterSearchText(origin: .yourStory, text: note)) }
    return ChapterSearchDocument(reference: MemoryReference(dayID: "2026-09-03", resultID: "test-result", revisionID: "r1", chapterID: id),
        pipelineVersion: "synthetic", recordedMode: .localInteractionPreview,
        savedStoryVersion: noteVersion ?? (note == nil ? 0 : 1), texts: texts)
}

private func searchCandidate(_ document: ChapterSearchDocument, origins: [ChapterSearchTextOrigin] = [.title]) -> ChapterSearchCandidate {
    ChapterSearchCandidate(token: document.token, matches: document.texts.filter { origins.contains($0.origin) }.map {
        ChapterSearchTextMatch(origin: $0.origin, contentRevision: $0.contentRevision)
    })
}

private enum SyntheticSearchError: Error { case failed }

private actor SearchScopeProbe: ChapterSearchSource {
    private var documents: [ChapterSearchDocument]
    private var failing = false
    private(set) var readCount = 0
    init(documents: [ChapterSearchDocument] = [searchDocument()]) { self.documents = documents }
    func snapshot() throws -> ChapterSearchSourceSnapshot {
        readCount += 1
        if failing { throw SyntheticSearchError.failed }
        return ChapterSearchSourceSnapshot(documents: documents)
    }
    func replace(_ documents: [ChapterSearchDocument]) { self.documents = documents }
    func setFailing(_ value: Bool) { failing = value }
}

private struct SyntheticImmediateSearchService: ChapterSearchService {
    let candidates: [ChapterSearchCandidate]
    func search(_ request: ChapterSearchRequest, in source: ChapterSearchSourceSnapshot) -> ChapterSearchResponse {
        ChapterSearchResponse(queryID: request.queryID, sourceRevision: source.sourceRevision,
            engineVersion: "synthetic-not-semantic-v1", indexVersion: "synthetic-index-v1", isComplete: true, candidates: candidates)
    }
}

/// Intentionally ignores cancellation to test generation guards; never linked to app runtime.
private actor SuspendedSearchService: ChapterSearchService {
    private(set) var requests: [ChapterSearchRequest] = []
    private var continuations: [Int: CheckedContinuation<ChapterSearchResponse, any Error>] = [:]
    private var observers: [(Int, CheckedContinuation<Void, Never>)] = []
    func search(_ request: ChapterSearchRequest, in source: ChapterSearchSourceSnapshot) async throws -> ChapterSearchResponse {
        let index = requests.count
        requests.append(request)
        return try await withCheckedThrowingContinuation { continuation in
            continuations[index] = continuation
            let ready = observers.filter { $0.0 <= requests.count }
            observers.removeAll { $0.0 <= requests.count }
            for (_, observer) in ready { observer.resume() }
        }
    }
    func waitForCalls(_ count: Int) async {
        guard requests.count < count else { return }
        await withCheckedContinuation { observers.append((count, $0)) }
    }
    func succeed(_ index: Int, candidates: [ChapterSearchCandidate]) {
        let request = requests[index]
        continuations.removeValue(forKey: index)?.resume(returning: ChapterSearchResponse(
            queryID: request.queryID, sourceRevision: request.sourceRevision,
            engineVersion: "synthetic-not-semantic-v1", indexVersion: "synthetic-index-v1", isComplete: true, candidates: candidates))
    }
    func fail(_ index: Int, error: any Error) { continuations.removeValue(forKey: index)?.resume(throwing: error) }
}
