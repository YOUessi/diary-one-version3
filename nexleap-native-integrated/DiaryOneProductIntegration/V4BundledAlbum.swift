import CryptoKit
import Foundation

/// Reopens a real, previously generated album for its acceptance account.
struct V4BundledAlbum: Sendable {
    private struct Dataset: Decodable {
        let day, label, scopeSHA256: String
        let width, height, durationSeconds: Double
    }
    private struct Receipt: Decodable { let model, request_id: String }
    private struct Answer: Decodable {
        struct Chapter: Decodable {
            struct Photo: Decodable { let id, role: String }
            let title, story: String
            let photos: [Photo]
        }
        let chapters: [Chapter]
    }
    let day: String
    let model: String
    let details: [MemoryDetailVM]

    static func load(for scope: String, in bundle: Bundle = .main) -> Self? {
        guard let folder = bundle.url(forResource: "SydneyDirectResult", withExtension: "bundle") else { return nil }
        return try? Self(folder: folder, scope: scope)
    }

    init?(folder: URL, scope: String) throws {
        func read<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
            try JSONDecoder().decode(type, from: Data(contentsOf: folder.appendingPathComponent(name)))
        }
        let data = try read("dataset.json", as: Dataset.self)
        let scopeHash = SHA256.hash(data: Data(scope.lowercased().utf8)).map { String(format: "%02x", $0) }.joined()
        guard scopeHash == data.scopeSHA256 else { return nil }
        let receipt = try read("receipt.json", as: Receipt.self)
        let answer = try read("answer.json", as: Answer.self)
        day = data.day
        model = receipt.model
        details = try answer.chapters.enumerated().map { index, chapter in
            let reference = MemoryReference(dayID: data.day, resultID: receipt.request_id,
                revisionID: receipt.request_id, chapterID: "sydney-100-C" + String(format: "%02d", index + 1))
            func url(_ id: String, _ ext: String) -> URL { folder.appendingPathComponent(id).appendingPathExtension(ext) }
            guard let cover = chapter.photos.first(where: { $0.role == "cover" }) else {
                throw V4IntegrationError.invalidResponse
            }
            let media = chapter.photos.map { photo in
                MemoryMediaVM(id: photo.id, kind: .originalVideo, url: url(photo.id, "mp4"), captureLabel: nil,
                    capturedByYou: false, presentationKind: .live, posterURL: url(photo.id, "jpg"),
                    durationSeconds: data.durationSeconds, hasAudio: false, aspectRatio: data.width / data.height)
            }
            return MemoryDetailVM(reference: reference, title: chapter.title, dateLabel: ArchiveMemoryDetailRepository.dateLabel(data.day),
                timeLabel: nil, tags: [data.label], aiStory: chapter.story, heroMedia: .init(url: url(cover.id, "jpg"), kind: .photo),
                media: media, heroLoopURL: url(cover.id, "mp4"))
        }
    }
    var feed: [DiaryFeedItemVM] {
        details.map { item in
            .chapter(.init(id: item.reference.chapterID, timeLabel: nil, title: item.title, tags: item.tags,
                story: item.aiStory, heroMedia: item.heroMedia, reference: item.reference, heroLoopURL: item.heroLoopURL))
        }
    }
    func documents(notes: any UserStoryStore) async throws -> [ChapterSearchDocument] {
        var docs: [ChapterSearchDocument] = []
        for detail in details {
            let note = try await notes.load(for: detail.reference)
            var texts = [ChapterSearchText(origin: .title, text: detail.title), .init(origin: .aiStory, text: detail.aiStory)]
            texts += detail.tags.map { .init(origin: .tag, text: $0) }
            if let text = note.text { texts.append(.init(origin: .yourStory, text: text)) }
            docs.append(.init(reference: detail.reference, pipelineVersion: model, recordedMode: nil,
                              savedStoryVersion: note.version, texts: texts))
        }
        return docs
    }
}
