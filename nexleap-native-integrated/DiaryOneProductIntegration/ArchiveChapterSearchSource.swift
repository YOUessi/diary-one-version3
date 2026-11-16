import Foundation
import CryptoKit

enum ChapterSearchTextOrigin: String, Sendable {
    case title, aiStory, yourStory, tag
}

/// Exact saved text, not a generated snippet or a semantic search result.
struct ChapterSearchText: Equatable, Sendable {
    let origin: ChapterSearchTextOrigin
    let text: String

    // A source fingerprint only. A future embedding cache must ALSO include its
    // model, chunking and index versions, and must remain in the injected user scope.
    var contentRevision: String {
        ChapterSearchFingerprint.make(["chapter-text-v1", origin.rawValue, text])
    }
}

struct ChapterSearchDocumentToken: Equatable, Sendable {
    let reference: MemoryReference
    let sourceRevision: String
}

struct ChapterSearchDocument: Equatable, Identifiable, Sendable {
    let reference: MemoryReference
    let pipelineVersion: String
    /// nil means unrecorded, never inferred to mean a real-model result.
    let recordedMode: MemoryPipelineMode?
    let savedStoryVersion: Int
    let texts: [ChapterSearchText]

    var id: String { reference.id }
    var token: ChapterSearchDocumentToken {
        ChapterSearchDocumentToken(reference: reference, sourceRevision:
            ChapterSearchFingerprint.make(
                ["chapter-source-v1", reference.id, pipelineVersion,
                 recordedMode?.rawValue ?? "UNRECORDED", String(savedStoryVersion)]
                + texts.map(\.contentRevision)
            )
        )
    }
}

struct ChapterSearchSourceSnapshot: Equatable, Sendable {
    let documents: [ChapterSearchDocument]
    var sourceRevision: String {
        ChapterSearchFingerprint.make(["chapter-scope-v1"] + documents.map { $0.token.sourceRevision })
    }
}

enum ChapterSearchSourceError: Error, Equatable {
    case ambiguousResultIdentity, ambiguousChapterIdentity, ambiguousRunMode, invalidSavedStory
}

/// APP058 local source adapter, connected to basic-search UI by APP070 composition.
/// No query, ranking, index persistence, network client, Photos access or raw media.
/// Stores are injected for one local user namespace; no caller-supplied account ID.
actor ArchiveChapterSearchSource: ChapterSearchSource {
    private let archive: FileDiaryArchive
    private let userStories: any UserStoryStore

    init(archive: FileDiaryArchive, userStories: any UserStoryStore) {
        self.archive = archive
        self.userStories = userStories
    }

    /// Deterministic day-descending, then saved Chapter order. This is not ranking.
    /// Each document reflects a saved read; multiple stores are NOT one transaction.
    /// Future query UI must also invalidate in-flight queries after save/delete and
    /// revalidate candidate tokens. This snapshot alone cannot promise live freshness.
    func snapshot() async throws -> ChapterSearchSourceSnapshot {
        let saved = try await archive.snapshot()
        let results = try currentResults(saved)
        var documents: [ChapterSearchDocument] = []
        for result in results {
            for chapter in result.chapters {
                try Task.checkCancellation()
                documents.append(try await document(chapter, in: result, archive: saved))
            }
        }
        try Task.checkCancellation()
        return ChapterSearchSourceSnapshot(documents: documents)
    }

    /// Reads only the requested current Chapter's note, never all notes/history.
    /// Old revision references return nil rather than silently redirecting to latest.
    func currentDocument(for reference: MemoryReference) async throws -> ChapterSearchDocument? {
        try Task.checkCancellation()
        let saved = try await archive.snapshot()
        guard let result = try currentResults(saved).first(where: {
            $0.day.rawValue == reference.dayID && $0.id == reference.resultID
                && $0.revisionID == reference.revisionID
        }), let chapter = result.chapters.first(where: { $0.id == reference.chapterID }) else { return nil }
        return try await document(chapter, in: result, archive: saved)
    }

    /// A source-read check, not a lock held until UI presentation. Errors propagate;
    /// inaccessible/corrupt storage must not be presented as a successful empty search.
    func isCurrent(_ token: ChapterSearchDocumentToken) async throws -> Bool {
        try await currentDocument(for: token.reference)?.token == token
    }

    private func currentResults(_ saved: DiaryArchiveSnapshot) throws -> [DiaryDayResult] {
        guard Set(saved.results.map(\.id)).count == saved.results.count else {
            throw ChapterSearchSourceError.ambiguousResultIdentity
        }
        let current = DiaryResultSelection.latestByDay(saved.results).values.sorted { $0.day > $1.day }
        for result in current {
            guard Set(result.chapters.map(\.id)).count == result.chapters.count else {
                throw ChapterSearchSourceError.ambiguousChapterIdentity
            }
        }
        return current
    }

    private func document(
        _ chapter: DiaryChapter, in result: DiaryDayResult, archive saved: DiaryArchiveSnapshot
    ) async throws -> ChapterSearchDocument {
        let reference = MemoryReference(dayID: result.day.rawValue, resultID: result.id,
                                        revisionID: result.revisionID, chapterID: chapter.id)
        let modes = Set(saved.runs.filter { $0.day == result.day && $0.resultID == result.id }.map(\.mode))
        guard modes.count <= 1 else { throw ChapterSearchSourceError.ambiguousRunMode }
        let story = try await userStories.load(for: reference)
        try Task.checkCancellation()
        guard story.version >= 0, story.version != 0 || story.text == nil,
              story.text.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? true
        else { throw ChapterSearchSourceError.invalidSavedStory }
        var texts = [ChapterSearchText(origin: .title, text: chapter.title),
                     ChapterSearchText(origin: .aiStory, text: chapter.story)]
        // Never use legacy chapter.userNote, unsaved editor text or note history.
        if let text = story.text { texts.append(ChapterSearchText(origin: .yourStory, text: text)) }
        // Match existing Diary/detail display labels, not invented topic aliases.
        // Keep each label separate so evidence never joins neighboring tags.
        texts += chapter.tagIDs.map {
            ChapterSearchText(origin: .tag, text: $0.replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ").lowercased().capitalized)
        }
        return ChapterSearchDocument(reference: reference, pipelineVersion: result.pipelineVersion,
                                     recordedMode: modes.first, savedStoryVersion: story.version, texts: texts)
    }
}

private enum ChapterSearchFingerprint {
    static func make(_ fields: [String]) -> String {
        // UTF-8 byte lengths disambiguate separators and preserve exact Unicode bytes.
        var bytes = Data()
        for field in fields {
            let value = Data(field.utf8)
            bytes.append(Data("\(value.count):".utf8))
            bytes.append(value)
        }
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}
