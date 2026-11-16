import Foundation
import Observation

@MainActor @Observable
final class UserStoryEditorModel: Identifiable {
    enum State: Equatable {
        case editing, saving, saveFailed, confirmDiscard, confirmRemove, removing, removeFailed
    }
    let id = UUID()
    let reference: MemoryReference
    let original: UserStorySnapshot
    var text: String
    private(set) var state: State = .editing
    private(set) var shouldDismiss = false
    private(set) var savedSnapshot: UserStorySnapshot?
    private(set) var failureIsConflict = false
    @ObservationIgnored private let store: any UserStoryStore
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var active = true

    init(reference: MemoryReference, snapshot: UserStorySnapshot, store: any UserStoryStore) {
        self.reference = reference
        original = snapshot
        text = snapshot.text ?? ""
        self.store = store
    }

    var isBusy: Bool { state == .saving || state == .removing }
    var isDirty: Bool { text != (original.text ?? "") }
    var canSave: Bool {
        active && !shouldDismiss && (state == .editing || state == .saveFailed)
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var hasConfirmation: Bool {
        [.confirmDiscard, .confirmRemove, .removing, .removeFailed].contains(state)
    }
    var preventsDismissal: Bool { isBusy || isDirty || hasConfirmation }

    func requestDismissal() {
        guard active, !isBusy else { return }
        if isDirty { state = .confirmDiscard }
        else { shouldDismiss = true }
    }
    func keepEditing() {
        guard active, !isBusy else { return }
        state = .editing
        failureIsConflict = false
    }
    func discard() {
        guard active, state == .confirmDiscard else { return }
        text = original.text ?? ""
        shouldDismiss = true
    }
    func requestRemoval() {
        guard active, !isBusy, original.text != nil else { return }
        state = .confirmRemove
    }

    func save() async {
        guard canSave else { return }
        state = .saving
        failureIsConflict = false
        let token = generation
        let input = text
        do {
            let snapshot = try await store.save(input, for: reference, expectedVersion: original.version)
            guard active, generation == token else { return }
            savedSnapshot = snapshot
            shouldDismiss = true
        } catch {
            guard active, generation == token else { return }
            failureIsConflict = (error as? UserStoryStoreError) == .conflict
            state = .saveFailed
        }
    }

    func remove() async {
        guard active, state == .confirmRemove || state == .removeFailed else { return }
        state = .removing
        failureIsConflict = false
        let token = generation
        do {
            let snapshot = try await store.remove(for: reference, expectedVersion: original.version)
            guard active, generation == token else { return }
            savedSnapshot = snapshot
            shouldDismiss = true
        } catch {
            guard active, generation == token else { return }
            failureIsConflict = (error as? UserStoryStoreError) == .conflict
            state = .removeFailed
        }
    }

    /// A completed write belongs to its original identity, but may not update a replaced UI.
    func deactivate() { active = false; generation += 1 }
}
