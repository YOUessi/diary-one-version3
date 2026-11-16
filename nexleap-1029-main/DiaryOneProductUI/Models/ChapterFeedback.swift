import Foundation

enum ChapterFeedbackReason: String, Codable, CaseIterable, Sendable {
    case inaccurateStory, wrongTimeOrPlace, other
    func title(_ language: D1AppLanguage) -> String {
        switch self {
        case .inaccurateStory: language.text("Story is inaccurate", "描述不准确")
        case .wrongTimeOrPlace: language.text("Wrong time or place", "时间或地点有误")
        case .other: language.text("Something else", "其他问题")
        }
    }
}

struct ChapterFeedback: Codable, Equatable, Sendable {
    let reference: MemoryReference
    let reason: ChapterFeedbackReason
    let note: String
    let savedAt: Date
}

/// Local-only storage seam. Saving feedback must never implicitly invoke an
/// algorithm, attach My story, upload media, or regenerate the day's result.
protocol ChapterFeedbackStore: Sendable {
    func load(for reference: MemoryReference) async throws -> ChapterFeedback?
    func save(_ feedback: ChapterFeedback) async throws
}

actor FileChapterFeedbackStore: ChapterFeedbackStore {
    enum Failure: Error { case corrupt }
    private let root: URL
    init(root: URL) { self.root = root }
    func load(for reference: MemoryReference) throws -> ChapterFeedback? {
        let file = root.appendingPathComponent(reference.id + ".json")
        let data: Data
        do { data = try Data(contentsOf: file) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { return nil }
        let value = try JSONDecoder().decode(ChapterFeedback.self, from: data)
        guard value.reference == reference else { throw Failure.corrupt }
        return value
    }
    func save(_ feedback: ChapterFeedback) throws {
        // Fail closed on an unreadable/corrupt prior draft rather than overwrite.
        _ = try load(for: feedback.reference)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var folder = root
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try JSONEncoder().encode(feedback).write(to: root.appendingPathComponent(feedback.reference.id + ".json"),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
