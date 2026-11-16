import Foundation
import Observation

enum ChapterSearchFailure: Equatable {
    case invalidQuery, sourceUnavailable, sourceChanged, invalidResponse, serviceFailed, unsupportedLocale
}

enum ChapterSearchPhase: Equatable {
    case idle, loading, results, noResults, unavailable
    case failed(ChapterSearchFailure)
}

/// APP060 provider-neutral flow; APP070 UI composition explicitly injects the
/// APP067 literal matcher. The standalone initializer remains unavailable by default.
@MainActor
@Observable
final class ChapterSearchSession {
    private let source: any ChapterSearchSource
    private let service: any ChapterSearchService
    private var operation: Task<Void, Never>?
    private var activeOperationID: UUID?

    private(set) var query = ""
    private(set) var localeIdentifier = ""
    private(set) var phase: ChapterSearchPhase = .idle
    private(set) var hits: [ChapterSearchHit] = []
    private(set) var engineVersion: String?
    private(set) var indexVersion: String?
    private(set) var acceptedSourceRevision: String?

    init(source: any ChapterSearchSource, service: any ChapterSearchService = UnavailableChapterSearchService()) {
        self.source = source
        self.service = service
    }

    func submit(_ text: String, localeIdentifier: String) async {
        invalidatePendingWork()
        query = text
        self.localeIdentifier = localeIdentifier
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { phase = .idle; return }
        guard !localeIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            phase = .failed(.invalidQuery); return
        }
        let id = UUID()
        activeOperationID = id
        phase = .loading
        let work = Task { [weak self] in
            guard let self else { return }
            await self.perform(id: id, text: text, localeIdentifier: localeIdentifier)
        }
        operation = work
        // Cancelling the caller also requests provider cancellation. Generation
        // checks remain mandatory: a provider may ignore cancellation or finish late.
        await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
            Task { @MainActor [weak self] in
                if self?.activeOperationID == id { self?.cancel() }
            }
        }
    }

    /// Keeps typed input for retry/navigation, but cannot keep obsolete result text.
    func cancel() {
        invalidatePendingWork()
        phase = .idle
    }

    /// UI/composition MUST call on successful note save/remove, archive refresh,
    /// account replacement and deletion. No automatic paid/network retry is started.
    func invalidateForSourceChange() {
        invalidatePendingWork()
        phase = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .idle : .failed(.sourceChanged)
    }

    private func invalidatePendingWork() {
        activeOperationID = nil
        operation?.cancel()
        operation = nil
        hits = []
        engineVersion = nil
        indexVersion = nil
        acceptedSourceRevision = nil
    }

    private func perform(id: UUID, text: String, localeIdentifier: String) async {
        defer { if activeOperationID == id { operation = nil; activeOperationID = nil } }
        var stageIsSourceRead = true
        do {
            try Task.checkCancellation()
            let searched = try await source.snapshot()
            guard activeOperationID == id else { return }
            try Task.checkCancellation()
            let request = ChapterSearchRequest(queryID: id, text: text, localeIdentifier: localeIdentifier,
                                               sourceRevision: searched.sourceRevision)
            stageIsSourceRead = false
            let response = try await service.search(request, in: searched)
            guard activeOperationID == id else { return }
            try Task.checkCancellation()
            // Re-read even for an empty response: new/deleted/edited source data
            // must not be falsely reported as a successfully searched empty library.
            stageIsSourceRead = true
            let current = try await source.snapshot()
            guard activeOperationID == id else { return }
            try Task.checkCancellation()
            stageIsSourceRead = false
            let accepted = try ChapterSearchResponseGate.admit(response, for: request, searched: searched, current: current)
            hits = accepted
            engineVersion = response.engineVersion
            indexVersion = response.indexVersion
            acceptedSourceRevision = current.sourceRevision
            phase = accepted.isEmpty ? .noResults : .results
        } catch {
            guard activeOperationID == id else { return }
            hits = []
            engineVersion = nil
            indexVersion = nil
            if error is CancellationError || Task.isCancelled { phase = .idle }
            else if stageIsSourceRead { phase = .failed(.sourceUnavailable) }
            else if case ChapterSearchServiceError.unavailable = error { phase = .unavailable }
            else if case ChapterSearchServiceError.unsupportedLocale = error { phase = .failed(.unsupportedLocale) }
            else if case ChapterSearchAdmissionError.sourceChanged = error { phase = .failed(.sourceChanged) }
            else if error is ChapterSearchAdmissionError { phase = .failed(.invalidResponse) }
            else { phase = .failed(.serviceFailed) }
        }
    }
}
