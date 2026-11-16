import SwiftUI
import Observation

/// A page owns its loop election. A second visible clip never starts alongside
/// the first; a deliberate video playback temporarily suspends silent loops.
@MainActor @Observable final class ChapterLoopCoordinator {
    private(set) var selectedID: String?
    private var candidates: [String: Double] = [:]
    var suspended = false

    func update(_ id: String, visibleFraction: Double) {
        guard !id.isEmpty else { return }
        candidates[id] = visibleFraction.isFinite ? min(1, max(0, visibleFraction)) : 0
        elect()
    }
    func remove(_ id: String) { candidates.removeValue(forKey: id); elect() }

    private func elect() {
        // Strict ordering first; approximate equality in a sort comparator is not
        // transitive. Keep a visible winner within 2% to avoid scroll-edge flicker.
        let best = candidates.filter { $0.value >= 0.5 }.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.first
        if let selectedID, let current = candidates[selectedID], current >= 0.5,
           let best, best.value - current <= 0.02 { return }
        selectedID = best?.key
    }
}
private struct ChapterLoopCoordinatorKey: EnvironmentKey {
    static let defaultValue: ChapterLoopCoordinator? = nil
}
extension EnvironmentValues {
    var chapterLoopCoordinator: ChapterLoopCoordinator? {
        get { self[ChapterLoopCoordinatorKey.self] }
        set { self[ChapterLoopCoordinatorKey.self] = newValue }
    }
}
