import Foundation
import Observation

/// An in-memory editor for a local presentation profile, never an upload or sign-in flow.
@MainActor @Observable
final class LocalProfileEditorModel {
    enum State: Equatable {
        case editing, preparingAvatar, saving, saveFailed, confirmDiscard
    }

    let original: LocalProfileSnapshot
    var displayName: String
    private(set) var avatarJPEG: Data?
    private(set) var state: State = .editing
    private(set) var savedSnapshot: LocalProfileSnapshot?
    private(set) var shouldDismiss = false
    private(set) var avatarFailed = false
    private(set) var failureIsConflict = false
    @ObservationIgnored private let store: any LocalProfileStore
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var active = true
    @ObservationIgnored private var avatarPreparation: Task<Data?, Error>?

    init(snapshot: LocalProfileSnapshot, store: any LocalProfileStore) {
        original = snapshot
        displayName = snapshot.displayName
        avatarJPEG = snapshot.avatarJPEG
        self.store = store
    }

    var isDirty: Bool {
        displayName != original.displayName || avatarJPEG != original.avatarJPEG
    }

    var isBusy: Bool { state == .preparingAvatar || state == .saving }

    var canSave: Bool {
        active && !shouldDismiss && isDirty
            && (state == .editing || state == .saveFailed)
            && displayName.utf8.count <= LocalProfileRules.maximumNameUTF8Bytes
            && !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func requestDismissal() {
        guard active, !shouldDismiss, state != .saving else { return }
        invalidateAvatarPreparation()
        avatarFailed = false
        failureIsConflict = false
        if isDirty {
            state = .confirmDiscard
        } else {
            state = .editing
            shouldDismiss = true
        }
    }

    func keepEditing() {
        guard active, !shouldDismiss, state == .confirmDiscard || state == .saveFailed else { return }
        state = .editing
        failureIsConflict = false
    }

    func discard() {
        guard active, !shouldDismiss, state == .confirmDiscard else { return }
        invalidateAvatarPreparation()
        displayName = original.displayName
        avatarJPEG = original.avatarJPEG
        avatarFailed = false
        failureIsConflict = false
        state = .editing
        shouldDismiss = true
    }

    /// Clear only the edit draft. Saving and discard semantics are unchanged.
    func removeAvatar() {
        guard active, !shouldDismiss, state != .saving, state != .confirmDiscard else { return }
        invalidateAvatarPreparation()
        avatarJPEG = nil
        avatarFailed = false
        failureIsConflict = false
        state = .editing
    }

    /// A cancelled or superseded picker never replaces the last completed avatar choice.
    func prepareAvatar(using operation: @escaping @Sendable () async throws -> Data?) async {
        guard active, !shouldDismiss,
              state == .editing || state == .saveFailed || state == .preparingAvatar else { return }
        invalidateAvatarPreparation()
        let token = generation
        let preparation = Task { try await operation() }
        avatarPreparation = preparation
        state = .preparingAvatar
        avatarFailed = false
        failureIsConflict = false

        do {
            let data = try await withTaskCancellationHandler {
                try await preparation.value
            } onCancel: {
                preparation.cancel()
            }
            guard active, !shouldDismiss, generation == token else { return }
            avatarPreparation = nil
            state = .editing
            guard !Task.isCancelled, !preparation.isCancelled else { return }
            if let data {
                try LocalProfileRules.validateAvatar(data)
                avatarJPEG = data
            }
        } catch {
            guard active, !shouldDismiss, generation == token else { return }
            avatarPreparation = nil
            state = .editing
            avatarFailed = !(error is CancellationError) && !Task.isCancelled && !preparation.isCancelled
        }
    }

    func save() async {
        guard canSave else { return }
        invalidateAvatarPreparation()
        let token = generation
        let name = displayName
        let avatar = avatarJPEG
        state = .saving
        avatarFailed = false
        failureIsConflict = false
        do {
            let snapshot = try await store.save(displayName: name, avatarJPEG: avatar,
                                                expectedVersion: original.version)
            guard active, generation == token else { return }
            savedSnapshot = snapshot
            shouldDismiss = true
        } catch {
            guard active, generation == token else { return }
            failureIsConflict = (error as? LocalProfileStoreError) == .conflict
            state = .saveFailed
        }
    }

    /// A completed disk write may stand, but a replaced screen must ignore its callback.
    func deactivate() {
        active = false
        invalidateAvatarPreparation()
    }

    private func invalidateAvatarPreparation() {
        generation += 1
        avatarPreparation?.cancel()
        avatarPreparation = nil
    }
}
