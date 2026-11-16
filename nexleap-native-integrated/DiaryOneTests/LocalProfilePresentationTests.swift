import Foundation
import Testing
@testable import DiaryOneInternal

@MainActor
struct LocalProfilePresentationTests {
    @Test func cancelledLoadDoesNotBlockReentryOrClearTheNewLoadingState() async {
        let source = SuspendedProfilePresentationSource()
        let model = LocalProfilePresentationStore(store: source)
        let first = Task { await model.load() }
        await source.waitUntilStarted(1)
        first.cancel()
        let second = Task { await model.load() }
        await source.waitUntilStarted(2)
        await source.finish(1, with: .success(.initial))
        await first.value
        #expect(model.isLoading)
        #expect(model.snapshot == nil)
        #expect(!model.loadFailed)
        let latest = snapshot(version: 2)
        await source.finish(2, with: .success(latest))
        await second.value
        #expect(model.snapshot == latest)
        #expect(!model.isLoading)
        #expect(!model.loadFailed)
        #expect(await source.loadCount == 2)
    }

    @Test func latestStartedLoadWinsEvenWhenOlderSuccessArrivesLast() async {
        let source = SuspendedProfilePresentationSource()
        let model = LocalProfilePresentationStore(store: source)
        let first = Task { await model.load() }
        await source.waitUntilStarted(1)
        let second = Task { await model.load() }
        await source.waitUntilStarted(2)
        let latest = snapshot(version: 3)
        await source.finish(2, with: .success(latest))
        await second.value
        await source.finish(1, with: .success(snapshot(version: 1)))
        await first.value
        #expect(model.snapshot == latest)
        #expect(!model.isLoading)
        #expect(!model.loadFailed)
    }

    @Test func olderFailureCannotReplaceTheLatestSuccessfulLoad() async {
        let source = SuspendedProfilePresentationSource()
        let model = LocalProfilePresentationStore(store: source)
        let first = Task { await model.load() }
        await source.waitUntilStarted(1)
        let second = Task { await model.load() }
        await source.waitUntilStarted(2)
        let latest = snapshot(version: 2)
        await source.finish(2, with: .success(latest))
        await second.value
        await source.finish(1, with: .failure(.inaccessible))
        await first.value
        #expect(model.snapshot == latest)
        #expect(!model.loadFailed)
        #expect(!model.isLoading)
    }

    @Test func olderFailureCannotEndANewerPendingLoad() async {
        let source = SuspendedProfilePresentationSource()
        let model = LocalProfilePresentationStore(store: source)
        let first = Task { await model.load() }
        await source.waitUntilStarted(1)
        let second = Task { await model.load() }
        await source.waitUntilStarted(2)
        await source.finish(1, with: .failure(.corrupt))
        await first.value
        #expect(model.isLoading)
        #expect(!model.loadFailed)
        #expect(model.snapshot == nil)
        let latest = snapshot(version: 2)
        await source.finish(2, with: .success(latest))
        await second.value
        #expect(model.snapshot == latest)
        #expect(!model.isLoading)
    }

    @Test(arguments: [false, true])
    func acceptedSaveClearsFailureAndInvalidatesOlderLoad(successfulOldLoad: Bool) async {
        let source = SuspendedProfilePresentationSource()
        let model = LocalProfilePresentationStore(store: source)
        let failed = Task { await model.load() }
        await source.waitUntilStarted(1)
        await source.finish(1, with: .failure(.inaccessible))
        await failed.value
        #expect(model.loadFailed)
        let stale = Task { await model.load() }
        await source.waitUntilStarted(2)
        let saved = snapshot(version: 7)
        model.accept(saved)
        #expect(model.snapshot == saved)
        #expect(!model.isLoading)
        #expect(!model.loadFailed)
        await source.finish(2, with: successfulOldLoad
            ? .success(snapshot(version: 1)) : .failure(.corrupt))
        await stale.value
        #expect(model.snapshot == saved)
        #expect(!model.loadFailed)
        #expect(!model.isLoading)
    }

    @Test func failedReloadKeepsTheOldSnapshotAndRetryRecovers() async {
        let source = SuspendedProfilePresentationSource()
        let model = LocalProfilePresentationStore(store: source)
        let old = snapshot(version: 1)
        let first = Task { await model.load() }
        await source.waitUntilStarted(1)
        await source.finish(1, with: .success(old))
        await first.value
        let reload = Task { await model.load() }
        await source.waitUntilStarted(2)
        #expect(model.snapshot == old)
        #expect(model.isLoading)
        await source.finish(2, with: .failure(.inaccessible))
        await reload.value
        #expect(model.snapshot == old)
        #expect(model.loadFailed)
        #expect(!model.isLoading)
        let retry = Task { await model.load() }
        await source.waitUntilStarted(3)
        #expect(model.snapshot == old)
        let latest = snapshot(version: 2)
        await source.finish(3, with: .success(latest))
        await retry.value
        #expect(model.snapshot == latest)
        #expect(!model.loadFailed)
        #expect(!model.isLoading)
    }

    @Test(arguments: [false, true])
    func cancelledCurrentLoadKeepsCachedSnapshotWithoutNewError(successfulRead: Bool) async {
        let source = SuspendedProfilePresentationSource()
        let model = LocalProfilePresentationStore(store: source)
        let old = snapshot(version: 1)
        model.accept(old)
        let reload = Task { await model.load() }
        await source.waitUntilStarted(1)
        reload.cancel()
        await source.finish(1, with: successfulRead
            ? .success(snapshot(version: 2)) : .failure(.inaccessible))
        await reload.value
        #expect(model.snapshot == old)
        #expect(!model.loadFailed)
        #expect(!model.isLoading)
    }

    @Test func activationBeforeInitialLoadDoesNotStartARead() async {
        let source = SuspendedProfilePresentationSource()
        let model = LocalProfilePresentationStore(store: source)
        await model.refreshOnActivation()
        #expect(await source.loadCount == 0)
        #expect(model.snapshot == nil)
        #expect(!model.isLoading)
        #expect(!model.loadFailed)
    }

    @Test func activationAfterInitialFailureDoesNotAutomaticallyRetry() async {
        let source = SuspendedProfilePresentationSource()
        let model = LocalProfilePresentationStore(store: source)
        let first = Task { await model.load() }
        await source.waitUntilStarted(1)
        await source.finish(1, with: .failure(.inaccessible))
        await first.value
        #expect(model.loadFailed)
        await model.refreshOnActivation()
        #expect(await source.loadCount == 1)
        #expect(model.snapshot == nil)
        #expect(model.loadFailed)
        #expect(!model.isLoading)

        // The user's explicit retry still works after an activation was skipped.
        let retry = Task { await model.load() }
        await source.waitUntilStarted(2)
        let recovered = snapshot(version: 1)
        await source.finish(2, with: .success(recovered))
        await retry.value
        #expect(model.snapshot == recovered)
        #expect(!model.loadFailed)
        #expect(!model.isLoading)
    }

    @Test func activationRefreshesACachedSuccessfullyLoadedProfile() async {
        let source = SuspendedProfilePresentationSource()
        let model = LocalProfilePresentationStore(store: source)
        let old = snapshot(version: 1)
        let first = Task { await model.load() }
        await source.waitUntilStarted(1)
        await source.finish(1, with: .success(old))
        await first.value
        let activation = Task { await model.refreshOnActivation() }
        await source.waitUntilStarted(2)
        #expect(model.snapshot == old)
        #expect(model.isLoading)
        let refreshed = snapshot(version: 2)
        await source.finish(2, with: .success(refreshed))
        await activation.value
        #expect(await source.loadCount == 2)
        #expect(model.snapshot == refreshed)
        #expect(!model.isLoading)
        #expect(!model.loadFailed)
    }

    @Test func activationDuringExplicitLoadDoesNotStartAnotherRead() async {
        let source = SuspendedProfilePresentationSource()
        let model = LocalProfilePresentationStore(store: source)
        let old = snapshot(version: 1)
        model.accept(old)
        let explicit = Task { await model.load() }
        await source.waitUntilStarted(1)
        await model.refreshOnActivation()
        #expect(await source.loadCount == 1)
        #expect(model.isLoading)
        #expect(model.snapshot == old)
        #expect(!model.loadFailed)
        let refreshed = snapshot(version: 2)
        await source.finish(1, with: .success(refreshed))
        await explicit.value
        #expect(model.snapshot == refreshed)
        #expect(!model.isLoading)
        #expect(!model.loadFailed)
    }

    private func snapshot(version: Int) -> LocalProfileSnapshot {
        LocalProfileSnapshot(version: version, displayName: "Profile \(version)", avatarJPEG: nil)
    }
}

private actor SuspendedProfilePresentationSource: LocalProfileStore {
    private var continuations: [Int: CheckedContinuation<LocalProfileSnapshot, Error>] = [:]
    private var waiters: [(Int, CheckedContinuation<Void, Never>)] = []
    private(set) var loadCount = 0

    /// Intentionally uncooperative cancellation makes stale completion paths deterministic.
    func load() async throws -> LocalProfileSnapshot {
        loadCount += 1
        let request = loadCount
        return try await withCheckedThrowingContinuation {
            continuations[request] = $0
            let ready = waiters.filter { $0.0 <= loadCount }
            waiters.removeAll { $0.0 <= loadCount }
            for (_, waiter) in ready { waiter.resume() }
        }
    }

    func save(displayName: String, avatarJPEG: Data?, expectedVersion: Int) throws -> LocalProfileSnapshot {
        throw LocalProfileStoreError.inaccessible
    }

    func waitUntilStarted(_ count: Int) async {
        if loadCount >= count { return }
        await withCheckedContinuation { waiters.append((count, $0)) }
    }

    func finish(_ request: Int, with result: Result<LocalProfileSnapshot, LocalProfileStoreError>) {
        guard let continuation = continuations.removeValue(forKey: request) else { return }
        switch result {
        case .success(let snapshot): continuation.resume(returning: snapshot)
        case .failure(let error): continuation.resume(throwing: error)
        }
    }
}
