import Foundation
import Observation
import SwiftUI

@MainActor @Observable
final class DemoLibrarySession {
    let catalog: NexleapDemoCatalog
    let notes: any UserStoryStore
    let feedback: any ChapterFeedbackStore
    private let starsURL: URL
    private(set) var starredIDs: Set<String> = []
    private(set) var storageError = false

    init(catalog: NexleapDemoCatalog, root: URL) {
        self.catalog = catalog
        notes = FileUserStoryStore(rootURL: root.appendingPathComponent("UserStories"))
        feedback = FileChapterFeedbackStore(root: root.appendingPathComponent("ChapterFeedback"))
        starsURL = root.appendingPathComponent("stars-v1.json")
        do {
            if FileManager.default.fileExists(atPath: starsURL.path) {
                starredIDs = try JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: starsURL))
            }
        } catch { storageError = true }
    }
    func toggleStar(_ id: String) {
        guard !storageError else { return }
        var next = starredIDs
        if !next.insert(id).inserted { next.remove(id) }
        do {
            try FileManager.default.createDirectory(at: starsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: starsURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            starredIDs = next
        } catch { storageError = true }
    }
    func dependencies(preserving real: ProductDependencies) -> ProductDependencies {
        ProductDependencies(diaryRepository: catalog, memoryRepository: catalog,
                            accountRepository: real.accountRepository, deviceGateway: real.deviceGateway,
                            localProfileStore: real.localProfileStore, detailRepository: catalog, userStoryStore: notes,
                            searchSource: DemoChapterSearchSource(catalog: catalog, notes: notes),
                            searchScopeID: "NexleapDemo1029")
    }
}

private struct DemoLibraryKey: EnvironmentKey {
    static let defaultValue: DemoLibrarySession? = nil
}
extension EnvironmentValues {
    var demoLibrary: DemoLibrarySession? {
        get { self[DemoLibraryKey.self] }
        set { self[DemoLibraryKey.self] = newValue }
    }
}
