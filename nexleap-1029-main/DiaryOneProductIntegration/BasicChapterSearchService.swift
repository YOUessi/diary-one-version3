import Foundation

enum BasicChapterSearchError: Error, Equatable {
    case invalidQuery, invalidLocale, mismatchedScope, ambiguousSource
}

/// APP067: literal text/tag search, NOT semantic retrieval or a fallback for it.
/// Scans only the injected current snapshot. No model, network, disk index or cache.
struct BasicChapterSearchService: ChapterSearchService {
    static let engineVersion = "basic-substring-and-v1"
    static let indexVersion = "no-index-current-snapshot-v1"

    func search(
        _ request: ChapterSearchRequest, in source: ChapterSearchSourceSnapshot
    ) async throws -> ChapterSearchResponse {
        try Task.checkCancellation()
        let terms = request.text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { throw BasicChapterSearchError.invalidQuery }
        guard !request.localeIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BasicChapterSearchError.invalidLocale
        }
        guard request.sourceRevision == source.sourceRevision else { throw BasicChapterSearchError.mismatchedScope }
        guard Set(source.documents.map(\.reference)).count == source.documents.count else {
            throw BasicChapterSearchError.ambiguousSource
        }
        let locale = Locale(identifier: request.localeIdentifier)
        var candidates: [ChapterSearchCandidate] = []
        for (position, document) in source.documents.enumerated() {
            // Cooperatively yield for larger snapshots, without moving work onto UI.
            if position.isMultiple(of: 16) { await Task.yield() }
            try Task.checkCancellation()
            var matchedFields: Set<Int> = []
            var allTermsFound = true
            for term in terms {
                try Task.checkCancellation()
                var found = false
                for (field, text) in document.texts.enumerated() {
                    try Task.checkCancellation()
                    if text.text.range(of: term, options: [.caseInsensitive, .widthInsensitive], locale: locale) != nil {
                        matchedFields.insert(field)
                        found = true
                    }
                }
                if !found { allTermsFound = false; break }
            }
            guard allTermsFound else { continue }
            let matches = document.texts.enumerated().compactMap { field, text in
                matchedFields.contains(field)
                    ? ChapterSearchTextMatch(origin: text.origin, contentRevision: text.contentRevision) : nil
            }
            candidates.append(ChapterSearchCandidate(token: document.token, matches: matches))
        }
        try Task.checkCancellation()
        // No relevance scoring, hidden top-K truncation or generated display text.
        return ChapterSearchResponse(queryID: request.queryID, sourceRevision: request.sourceRevision,
                                     engineVersion: Self.engineVersion, indexVersion: Self.indexVersion,
                                     isComplete: true, candidates: candidates)
    }
}
