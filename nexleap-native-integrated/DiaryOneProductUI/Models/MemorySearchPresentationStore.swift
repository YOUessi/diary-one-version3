import Foundation
import Observation

struct MemorySearchRow: Identifiable, Equatable, Sendable {
    let document: ChapterSearchDocument
    let heroMedia: DiaryMediaVM?
    var presentationTags: [String]? = nil
    var id: String { document.id }
    var reference: MemoryReference { document.reference }
    var title: String { document.texts.first { $0.origin == .title }?.text ?? "" }
    var excerpt: String { document.texts.first { $0.origin == .aiStory }?.text ?? "" }
    var tags: [String] { presentationTags ?? document.texts.filter { $0.origin == .tag }.map(\.text) }
    var dateLabel: String { ArchiveMemoryDetailRepository.dateLabel(reference.dayID) }
}

struct UnavailableChapterSearchSource: ChapterSearchSource {
    func snapshot() throws -> ChapterSearchSourceSnapshot { throw ChapterSearchServiceError.unavailable }
}

/// APP070/071: one injected user scope, explicit text submission, no network fallback.
/// Rows publish only after both query admission AND media-stage source revalidation.
@MainActor @Observable
final class MemorySearchPresentationStore {
    private let source: any ChapterSearchSource
    private let details: any MemoryDetailRepository
    private let session: ChapterSearchSession
    private var generation = UUID()
    private var acceptedRevision: String?
    private var heldRows: [MemorySearchRow] = []
    private var heldPhase: ChapterSearchPhase?

    private(set) var query = ""
    private(set) var phase: ChapterSearchPhase = .idle
    private(set) var rows: [MemorySearchRow] = []

    init(source: any ChapterSearchSource, details: any MemoryDetailRepository,
         service: any ChapterSearchService = BasicChapterSearchService()) {
        self.source = source
        self.details = details
        session = ChapterSearchSession(source: source, service: service)
    }

    func editQuery(_ text: String) {
        guard text != query else { return }
        clearPending()
        query = text
        phase = .idle
    }

    func submit(localeIdentifier: String) async {
        clearPending()
        let id = generation
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { phase = .idle; return }
        phase = .loading
        await session.submit(query, localeIdentifier: localeIdentifier)
        guard generation == id, !Task.isCancelled else { return }
        guard session.phase == .results || session.phase == .noResults,
              let revision = session.acceptedSourceRevision else { phase = session.phase; return }
        var resolved: [MemorySearchRow] = []
        for hit in session.hits {
            // Optional media is not a search text source. Missing/corrupt media must
            // not silently drop a valid text hit or replace it with illustrative art.
            let detail = try? await details.detail(for: hit.document.reference)
            guard generation == id, !Task.isCancelled else { return }
            let validDetail = detail?.reference == hit.document.reference ? detail : nil
            // Demo aliases remain searchable, but their translations are not extra
            // visible tags. Real service/user content is never translated here.
            let presentationTags = validDetail?.isDemo == true
                ? validDetail?.tags.map { DemoCopy.text($0, locale: Locale(identifier: localeIdentifier)) }
                : nil
            resolved.append(MemorySearchRow(document: hit.document,
                heroMedia: validDetail?.heroMedia, presentationTags: presentationTags))
        }
        do {
            let current = try await source.snapshot()
            guard generation == id, !Task.isCancelled else { return }
            guard current.sourceRevision == revision else { invalidateForSourceChange(); return }
            rows = resolved
            acceptedRevision = revision
            phase = session.phase
        } catch {
            guard generation == id else { return }
            failSourceRead()
        }
    }

    /// Called synchronously on successful note writes and archive refresh events.
    func invalidateForSourceChange() {
        clearPending()
        session.invalidateForSourceChange()
        phase = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .idle : .failed(.sourceChanged)
    }

    /// Hide cached rows before returning to a page or bringing the app foreground.
    /// Input and a private validated cache survive; obsolete rows are never rendered.
    func suspend() {
        // Leaving a tab/page must also invalidate a pending tap's freshness read,
        // otherwise it could push a detail after the user has already left.
        generation = UUID()
        if phase == .results || phase == .noResults {
            heldRows = rows
            heldPhase = phase
            rows = []
            phase = .loading
        } else if acceptedRevision == nil {
            session.cancel()
            if phase == .loading { phase = .idle }
        }
    }

    @discardableResult func revalidate() async -> Bool {
        guard let revision = acceptedRevision else { return false }
        suspend()
        generation = UUID()
        let id = generation
        do {
            let current = try await source.snapshot()
            guard generation == id, !Task.isCancelled else { return false }
            guard current.sourceRevision == revision else { invalidateForSourceChange(); return false }
            rows = heldRows
            phase = heldPhase ?? (rows.isEmpty ? .noResults : .results)
            heldRows = []
            heldPhase = nil
            return true
        } catch {
            guard generation == id else { return false }
            failSourceRead()
            return false
        }
    }

    /// Revalidate the whole accepted scope (including added/deleted non-hit chapters)
    /// immediately before navigating. Never rebase an old hit onto a new revision.
    func referenceToOpen(_ rowID: String) async -> MemoryReference? {
        guard rows.contains(where: { $0.id == rowID }), await revalidate() else { return nil }
        return rows.first { $0.id == rowID }?.reference
    }

    private func clearPending() {
        generation = UUID()
        session.cancel()
        rows = []; heldRows = []; heldPhase = nil; acceptedRevision = nil
    }

    private func failSourceRead() {
        clearPending()
        phase = .failed(.sourceUnavailable)
    }
}
