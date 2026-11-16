import Foundation

protocol ChapterSearchSource: Sendable {
    func snapshot() async throws -> ChapterSearchSourceSnapshot
}

struct ChapterSearchRequest: Equatable, Sendable {
    let queryID: UUID
    let text: String
    let localeIdentifier: String
    let sourceRevision: String
}

struct ChapterSearchTextMatch: Equatable, Sendable {
    let origin: ChapterSearchTextOrigin
    let contentRevision: String
}

struct ChapterSearchCandidate: Equatable, Sendable {
    let token: ChapterSearchDocumentToken
    let matches: [ChapterSearchTextMatch]
}

struct ChapterSearchResponse: Sendable {
    let queryID: UUID
    let sourceRevision: String
    let engineVersion: String
    let indexVersion: String
    /// This first contract accepts complete responses only. A future paged service
    /// needs a separately validated cursor contract; partial recall is not exhaustion.
    let isComplete: Bool
    let candidates: [ChapterSearchCandidate]
}

enum ChapterSearchServiceError: Error {
    case unavailable, unsupportedLocale
}

/// An injected retrieval implementation, NOT a generation/chat endpoint.
/// Only a separately approved provider may implement networking/model inference.
/// Protocol conformance and version labels do not establish semantic quality.
protocol ChapterSearchService: Sendable {
    func search(_ request: ChapterSearchRequest, in source: ChapterSearchSourceSnapshot) async throws -> ChapterSearchResponse
}

struct UnavailableChapterSearchService: ChapterSearchService {
    func search(_ request: ChapterSearchRequest, in source: ChapterSearchSourceSnapshot) async throws -> ChapterSearchResponse {
        throw ChapterSearchServiceError.unavailable
    }
}

struct ChapterSearchHit: Equatable, Identifiable, Sendable {
    let document: ChapterSearchDocument
    let matchedOrigins: [ChapterSearchTextOrigin]
    var id: String { document.id }
}

enum ChapterSearchAdmissionError: Error, Equatable {
    case mismatchedQuery, mismatchedScope, sourceChanged, invalidIdentity
    case incompleteResponse, unknownCandidate, staleCandidate, invalidMatch
}

enum ChapterSearchResponseGate {
    static func admit(
        _ response: ChapterSearchResponse,
        for request: ChapterSearchRequest,
        searched: ChapterSearchSourceSnapshot,
        current: ChapterSearchSourceSnapshot
    ) throws -> [ChapterSearchHit] {
        guard response.queryID == request.queryID else { throw ChapterSearchAdmissionError.mismatchedQuery }
        guard request.sourceRevision == searched.sourceRevision,
              response.sourceRevision == request.sourceRevision else { throw ChapterSearchAdmissionError.mismatchedScope }
        guard current.sourceRevision == searched.sourceRevision else { throw ChapterSearchAdmissionError.sourceChanged }
        guard !response.engineVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !response.indexVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ChapterSearchAdmissionError.invalidIdentity
        }
        guard response.isComplete else { throw ChapterSearchAdmissionError.incompleteResponse }
        guard Set(searched.documents.map(\.reference)).count == searched.documents.count else {
            throw ChapterSearchAdmissionError.invalidIdentity
        }
        let documents = Dictionary(uniqueKeysWithValues: searched.documents.map { ($0.reference, $0) })
        var order: [MemoryReference] = []
        var matched: [MemoryReference: Set<ChapterSearchTextOrigin>] = [:]
        for candidate in response.candidates {
            guard let document = documents[candidate.token.reference] else { throw ChapterSearchAdmissionError.unknownCandidate }
            guard candidate.token == document.token else { throw ChapterSearchAdmissionError.staleCandidate }
            guard !candidate.matches.isEmpty else { throw ChapterSearchAdmissionError.invalidMatch }
            for match in candidate.matches {
                guard document.texts.contains(where: {
                    $0.origin == match.origin && $0.contentRevision == match.contentRevision
                }) else { throw ChapterSearchAdmissionError.invalidMatch }
            }
            if matched[document.reference] == nil { order.append(document.reference) }
            matched[document.reference, default: []].formUnion(candidate.matches.map(\.origin))
        }
        // Keep provider order, collapse a Chapter matched through multiple sources.
        // No scores, fabricated snippets or provider-supplied display text reach UI.
        return order.compactMap { reference in
            guard let document = documents[reference], let origins = matched[reference] else { return nil }
            var seen: Set<ChapterSearchTextOrigin> = []
            let orderedOrigins = document.texts.map(\.origin).filter {
                origins.contains($0) && seen.insert($0).inserted
            }
            return ChapterSearchHit(document: document, matchedOrigins: orderedOrigins)
        }
    }
}
