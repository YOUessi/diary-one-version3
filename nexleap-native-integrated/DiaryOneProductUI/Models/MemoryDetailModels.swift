import Foundation
import CryptoKit

/// APP047: identity is structured, never parsed from a display ID or rebased to "latest".
struct MemoryReference: Codable, Hashable, Identifiable, Sendable {
    let dayID: String
    let resultID: String
    let revisionID: String
    let chapterID: String

    var id: String {
        // Length prefixes make even IDs containing separators unambiguous.
        let fields = [dayID, resultID, revisionID, chapterID]
        let bytes = Data(fields.map { "\($0.utf8.count):\($0)" }.joined().utf8)
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}

enum MemoryMediaSourceKind: String, Hashable, Sendable {
    case photo, originalVideo, unknown
}

/// Presentation is supplied independently of acquisition provenance. Importing a
/// video does not turn it into a manual capture or a Live clip.
enum MemoryMediaPresentationKind: String, Hashable, Sendable {
    case photo, live, video, unspecified
}

struct MemoryMediaVM: Identifiable, Hashable, Sendable {
    let id: String
    let kind: MemoryMediaSourceKind
    let url: URL?
    let captureLabel: String?
    let capturedByYou: Bool
    var presentationKind: MemoryMediaPresentationKind = .unspecified
    var posterURL: URL? = nil
    var durationSeconds: Double? = nil
    var hasAudio: Bool? = nil
    var focusTimeMS: Int? = nil
    var aspectRatio: Double? = nil

    var sourceCaption: String {
        [captureLabel, kind == .originalVideo ? "Original video" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var diaryMedia: DiaryMediaVM? {
        guard let url, kind != .unknown else { return nil }
        return DiaryMediaVM(url: url, kind: kind == .photo ? .photo : .video, focusTimeMS: focusTimeMS)
    }
}

struct MemoryDetailVM: Identifiable, Equatable, Sendable {
    let reference: MemoryReference
    let title: String
    let dateLabel: String
    let timeLabel: String?
    let tags: [String]
    let aiStory: String
    let heroMedia: DiaryMediaVM?
    let media: [MemoryMediaVM]
    var isDemo = false
    var heroLoopURL: URL? = nil
    var id: MemoryReference { reference }
}

protocol MemoryDetailRepository: Sendable {
    func detail(for reference: MemoryReference) async throws -> MemoryDetailVM?
}

struct UnavailableMemoryDetailRepository: MemoryDetailRepository {
    func detail(for reference: MemoryReference) async throws -> MemoryDetailVM? { nil }
}

struct UserStorySnapshot: Equatable, Sendable {
    let version: Int
    let text: String?
    static let empty = UserStorySnapshot(version: 0, text: nil)
}

enum UserStoryStoreError: Error, Equatable {
    case invalidText, conflict, corrupt, unsupportedSchema, inaccessible
}

protocol UserStoryStore: Sendable {
    func load(for reference: MemoryReference) async throws -> UserStorySnapshot
    func save(_ text: String, for reference: MemoryReference, expectedVersion: Int) async throws -> UserStorySnapshot
    func remove(for reference: MemoryReference, expectedVersion: Int) async throws -> UserStorySnapshot
}

/// Only for intentionally non-persistent legacy previews; live dependencies always inject a file store.
actor PreviewUserStoryStore: UserStoryStore {
    private var values: [MemoryReference: UserStorySnapshot] = [:]
    func load(for reference: MemoryReference) -> UserStorySnapshot { values[reference] ?? .empty }
    func save(_ text: String, for reference: MemoryReference, expectedVersion: Int) throws -> UserStorySnapshot {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw UserStoryStoreError.invalidText
        }
        return try update(text, reference, expectedVersion)
    }
    func remove(for reference: MemoryReference, expectedVersion: Int) throws -> UserStorySnapshot {
        try update(nil, reference, expectedVersion)
    }
    private func update(_ text: String?, _ reference: MemoryReference, _ version: Int) throws -> UserStorySnapshot {
        guard load(for: reference).version == version else { throw UserStoryStoreError.conflict }
        let next = UserStorySnapshot(version: version + 1, text: text)
        values[reference] = next
        return next
    }
}
