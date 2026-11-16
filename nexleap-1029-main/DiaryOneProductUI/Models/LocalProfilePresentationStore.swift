import Foundation
import Observation

/// A local profile has no relationship to sign-in, subscription or cloud authorization.
@MainActor @Observable
final class LocalProfilePresentationStore {
    private(set) var snapshot: LocalProfileSnapshot?
    private(set) var loadFailed = false
    private(set) var isLoading = false
    private let store: any LocalProfileStore
    private var generation = 0

    init(store: any LocalProfileStore) { self.store = store }

    func refreshOnActivation() async {
        // The initial task owns the first read. An activation event must not consume
        // its failure or supersede an explicit retry that is still in flight.
        guard snapshot != nil, !isLoading else { return }
        await load()
    }

    func load() async {
        // A new appearance/refresh supersedes even a cancelled, not-yet-returned load.
        generation += 1
        let ticket = generation
        isLoading = true
        do {
            let loaded = try await store.load()
            guard ticket == generation, !Task.isCancelled else {
                if ticket == generation { isLoading = false }
                return
            }
            snapshot = loaded
            loadFailed = false
        } catch {
            guard ticket == generation else { return }
            if !Task.isCancelled { loadFailed = true }
        }
        isLoading = false
    }

    func accept(_ saved: LocalProfileSnapshot) {
        generation += 1
        snapshot = saved
        isLoading = false
        loadFailed = false
    }
}
