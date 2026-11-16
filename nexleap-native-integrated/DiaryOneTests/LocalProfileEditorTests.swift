import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import DiaryOneInternal

@MainActor
struct LocalProfileEditorTests {
    @Test func unchangedProfileCannotSaveAndClosesWithoutConfirmation() async throws {
        let store = PreviewLocalProfileStore()
        let model = LocalProfileEditorModel(snapshot: .initial, store: store)
        #expect(!model.isDirty)
        #expect(!model.canSave)
        await model.save()
        model.requestDismissal()
        #expect(model.shouldDismiss)
        #expect(model.state == .editing)
        #expect(model.savedSnapshot == nil)
        #expect(await store.load() == .initial)
    }

    @Test func emptyUnicodeWhitespaceAndExcessiveUTF8CannotSave() {
        let model = LocalProfileEditorModel(snapshot: .initial, store: PreviewLocalProfileStore())
        for name in ["", " \n\t ", "\u{2003}\u{3000}\u{00a0}\n",
                     String(repeating: "中", count: LocalProfileRules.maximumNameUTF8Bytes / 3 + 1)] {
            model.displayName = name
            #expect(!model.canSave)
        }
        model.displayName = String(repeating: "x", count: LocalProfileRules.maximumNameUTF8Bytes)
        #expect(model.canSave)
        model.displayName = "  我的名字 🎈  "
        #expect(model.canSave)
    }

    @Test func dirtyBackRequiresConfirmationAndKeepEditingPreservesExactDraft() async throws {
        let store = PreviewLocalProfileStore()
        let model = LocalProfileEditorModel(snapshot: .initial, store: store)
        let name = "  Gordon 中文 🎈\n"
        model.displayName = name
        model.requestDismissal()
        #expect(model.state == .confirmDiscard)
        #expect(!model.shouldDismiss)
        #expect(!model.canSave)
        await model.save()
        #expect(await store.load() == .initial)
        model.keepEditing()
        #expect(model.state == .editing)
        #expect(model.displayName == name)
        #expect(model.canSave)
    }

    @Test func discardRestoresBothOriginalFieldsWithoutWritingADraft() async throws {
        let store = PreviewLocalProfileStore()
        let originalAvatar = try jpeg(red: 0.2)
        let original = try await store.save(displayName: "Saved", avatarJPEG: originalAvatar, expectedVersion: 0)
        let model = LocalProfileEditorModel(snapshot: original, store: store)
        let newAvatar = try jpeg(red: 0.8)
        model.displayName = "Unsaved"
        await model.prepareAvatar { newAvatar }
        model.requestDismissal()
        #expect(model.state == .confirmDiscard)
        model.discard()
        #expect(model.shouldDismiss)
        #expect(model.displayName == original.displayName)
        #expect(model.avatarJPEG == originalAvatar)
        #expect(!model.canSave)
        #expect(!model.isDirty)
        #expect(model.savedSnapshot == nil)
        #expect(await store.load() == original)
        await model.prepareAvatar { newAvatar }
        await model.save()
        #expect(model.avatarJPEG == originalAvatar)
        #expect(await store.load() == original)
    }

    @Test func saveCommitsNicknameAndAvatarTogetherWithoutTrimmingValidInput() async throws {
        let store = PreviewLocalProfileStore()
        let model = LocalProfileEditorModel(snapshot: .initial, store: store)
        let avatar = try jpeg()
        let name = "  自己的名字 🎈\n"
        model.displayName = name
        await model.prepareAvatar { avatar }
        #expect(model.avatarJPEG == avatar)
        #expect(model.canSave)
        #expect(await store.load() == .initial)
        await model.save()
        let expected = LocalProfileSnapshot(version: 1, displayName: name, avatarJPEG: avatar)
        #expect(model.shouldDismiss)
        #expect(model.savedSnapshot == expected)
        #expect(await store.load() == expected)
        #expect(!model.canSave)
        await model.save()
        #expect(await store.load() == expected)
    }

    @Test func saveFailureKeepsDraftAndExplicitRetryUsesSameOriginalVersion() async throws {
        let store = SuspendedProfileEditorStore()
        let model = LocalProfileEditorModel(snapshot: .initial, store: store)
        let avatar = try jpeg()
        model.displayName = "  Unsaved 名字 "
        await model.prepareAvatar { avatar }
        let first = Task { await model.save() }
        await store.waitUntilStarted()
        await store.finish(.failure(.inaccessible))
        await first.value
        #expect(model.state == .saveFailed)
        #expect(!model.failureIsConflict)
        #expect(!model.shouldDismiss)
        #expect(model.displayName == "  Unsaved 名字 ")
        #expect(model.avatarJPEG == avatar)
        #expect(model.canSave)
        let retry = Task { await model.save() }
        await store.waitUntilStarted(2)
        #expect(await store.expectedVersions == [0, 0])
        let saved = LocalProfileSnapshot(version: 1, displayName: model.displayName, avatarJPEG: avatar)
        await store.finish(.success(saved))
        await retry.value
        #expect(model.shouldDismiss)
        #expect(model.savedSnapshot == saved)
    }

    @Test func conflictIsVisibleAndRetryNeverOverwritesANewerProfile() async throws {
        let store = PreviewLocalProfileStore()
        let latest = try await store.save(displayName: "Newer saved", avatarJPEG: nil, expectedVersion: 0)
        let model = LocalProfileEditorModel(snapshot: .initial, store: store)
        model.displayName = "My unsaved edit"
        await model.save()
        #expect(model.state == .saveFailed)
        #expect(model.failureIsConflict)
        #expect(!model.shouldDismiss)
        #expect(model.displayName == "My unsaved edit")
        await model.save()
        #expect(await store.load() == latest)
        model.keepEditing()
        #expect(!model.failureIsConflict)
        #expect(model.displayName == "My unsaved edit")
    }

    @Test func saveBlocksRepeatedWriteBackDiscardAndNewAvatarPreparation() async {
        let store = SuspendedProfileEditorStore()
        let model = LocalProfileEditorModel(snapshot: .initial, store: store)
        model.displayName = "Input"
        let saving = Task { await model.save() }
        await store.waitUntilStarted()
        #expect(model.isBusy)
        #expect(!model.canSave)
        await model.save()
        model.requestDismissal()
        model.keepEditing()
        model.discard()
        await model.prepareAvatar { throw AvatarPreparationTestError.failed }
        #expect(model.state == .saving)
        #expect(!model.avatarFailed)
        #expect(!model.shouldDismiss)
        #expect(await store.writeCount == 1)
        #expect(await store.names == ["Input"])
        await store.finish(.success(.init(version: 1, displayName: "Input", avatarJPEG: nil)))
        await saving.value
        #expect(model.shouldDismiss)
    }

    @Test func deactivationIgnoresLateSaveSuccessAndPreventsMoreWrites() async {
        let store = SuspendedProfileEditorStore()
        let model = LocalProfileEditorModel(snapshot: .initial, store: store)
        model.displayName = "Input"
        let saving = Task { await model.save() }
        await store.waitUntilStarted()
        model.deactivate()
        await store.finish(.success(.init(version: 1, displayName: "Input", avatarJPEG: nil)))
        await saving.value
        #expect(model.savedSnapshot == nil)
        #expect(!model.shouldDismiss)
        #expect(!model.canSave)
        model.requestDismissal()
        await model.save()
        #expect(await store.writeCount == 1)
    }

    @Test func deactivationIgnoresLateSaveFailure() async {
        let store = SuspendedProfileEditorStore()
        let model = LocalProfileEditorModel(snapshot: .initial, store: store)
        model.displayName = "Input"
        let saving = Task { await model.save() }
        await store.waitUntilStarted()
        model.deactivate()
        await store.finish(.failure(.conflict))
        await saving.value
        #expect(!model.failureIsConflict)
        #expect(model.state == .saving)
        #expect(model.savedSnapshot == nil)
    }

    @Test func pickerCancellationKeepsExistingAvatarAndNeverCreatesAnError() async throws {
        let avatar = try jpeg()
        let snapshot = LocalProfileSnapshot(version: 1, displayName: "Saved", avatarJPEG: avatar)
        let model = LocalProfileEditorModel(snapshot: snapshot, store: PreviewLocalProfileStore())
        await model.prepareAvatar { nil }
        #expect(model.avatarJPEG == avatar)
        #expect(!model.avatarFailed)
        #expect(!model.isDirty)
        #expect(!model.canSave)
        await model.prepareAvatar { throw CancellationError() }
        #expect(model.state == .editing)
        #expect(!model.avatarFailed)
        #expect(model.avatarJPEG == avatar)
    }

    @Test func failedOrInvalidAvatarLeavesLastCompletedImageAndCanBeRetried() async throws {
        let old = try jpeg(red: 0.2), new = try jpeg(red: 0.8)
        let model = LocalProfileEditorModel(snapshot: .init(version: 1, displayName: "Saved", avatarJPEG: old),
                                            store: PreviewLocalProfileStore())
        await model.prepareAvatar { throw AvatarPreparationTestError.failed }
        #expect(model.avatarFailed)
        #expect(model.avatarJPEG == old)
        #expect(model.state == .editing)
        await model.prepareAvatar { Data([1, 2, 3, 4]) }
        #expect(model.avatarFailed)
        #expect(model.avatarJPEG == old)
        await model.prepareAvatar { new }
        #expect(!model.avatarFailed)
        #expect(model.avatarJPEG == new)
        #expect(model.canSave)
    }

    @Test func cancelledUITaskCannotApplyAnUncooperativePickerResult() async throws {
        let pending = SuspendedAvatarPreparation()
        let model = LocalProfileEditorModel(snapshot: .initial, store: PreviewLocalProfileStore())
        let avatar = try jpeg()
        let loading = Task { await model.prepareAvatar { try await pending.load() } }
        await pending.waitUntilStarted()
        loading.cancel()
        await pending.finish(.success(avatar))
        await loading.value
        #expect(model.state == .editing)
        #expect(model.avatarJPEG == nil)
        #expect(!model.avatarFailed)
        #expect(!model.isDirty)
    }

    @Test func newerAvatarWinsEvenWhenAnOlderSelectionFailsLater() async throws {
        let old = SuspendedAvatarPreparation(), new = SuspendedAvatarPreparation()
        let model = LocalProfileEditorModel(snapshot: .initial, store: PreviewLocalProfileStore())
        let latestAvatar = try jpeg()
        let first = Task { await model.prepareAvatar { try await old.load() } }
        await old.waitUntilStarted()
        let second = Task { await model.prepareAvatar { try await new.load() } }
        await new.waitUntilStarted()
        await new.finish(.success(latestAvatar))
        await second.value
        await old.finish(.failure(AvatarPreparationTestError.failed))
        await first.value
        #expect(model.avatarJPEG == latestAvatar)
        #expect(!model.avatarFailed)
        #expect(model.state == .editing)
    }

    @Test func olderCompletionCannotClearTheNewerLoadingState() async throws {
        let old = SuspendedAvatarPreparation(), new = SuspendedAvatarPreparation()
        let store = PreviewLocalProfileStore()
        let model = LocalProfileEditorModel(snapshot: .initial, store: store)
        let oldAvatar = try jpeg(red: 0.2), newAvatar = try jpeg(red: 0.8)
        model.displayName = "Draft"
        let first = Task { await model.prepareAvatar { try await old.load() } }
        await old.waitUntilStarted()
        let second = Task { await model.prepareAvatar { try await new.load() } }
        await new.waitUntilStarted()
        await old.finish(.success(oldAvatar))
        await first.value
        #expect(model.state == .preparingAvatar)
        #expect(model.isBusy)
        #expect(!model.canSave)
        #expect(model.avatarJPEG == nil)
        await model.save()
        #expect(await store.load() == .initial)
        await new.finish(.success(newAvatar))
        await second.value
        #expect(model.state == .editing)
        #expect(model.avatarJPEG == newAvatar)
        #expect(model.canSave)
    }

    @Test func backDuringAvatarPreparationClosesAnOtherwiseUnchangedEditor() async throws {
        let pending = SuspendedAvatarPreparation()
        let model = LocalProfileEditorModel(snapshot: .initial, store: PreviewLocalProfileStore())
        let avatar = try jpeg()
        let loading = Task { await model.prepareAvatar { try await pending.load() } }
        await pending.waitUntilStarted()
        model.requestDismissal()
        #expect(model.shouldDismiss)
        #expect(model.state == .editing)
        await pending.finish(.success(avatar))
        await loading.value
        #expect(model.avatarJPEG == nil)
        #expect(!model.avatarFailed)
    }

    @Test func cancelledAvatarCannotReturnAfterBackKeepEditingAndSave() async throws {
        let pending = SuspendedAvatarPreparation()
        let store = PreviewLocalProfileStore()
        let model = LocalProfileEditorModel(snapshot: .initial, store: store)
        let avatar = try jpeg()
        model.displayName = "Completed draft"
        let loading = Task { await model.prepareAvatar { try await pending.load() } }
        await pending.waitUntilStarted()
        model.requestDismissal()
        #expect(model.state == .confirmDiscard)
        #expect(!model.shouldDismiss)
        #expect(!model.isBusy)
        model.keepEditing()
        #expect(model.canSave)
        await model.save()
        await pending.finish(.success(avatar))
        await loading.value
        let saved = LocalProfileSnapshot(version: 1, displayName: "Completed draft", avatarJPEG: nil)
        #expect(model.shouldDismiss)
        #expect(model.savedSnapshot == saved)
        #expect(model.avatarJPEG == nil)
        #expect(await store.load() == saved)
    }

    @Test func deactivatedEditorIgnoresAvatarCompletionAndFurtherInteraction() async throws {
        let pending = SuspendedAvatarPreparation()
        let model = LocalProfileEditorModel(snapshot: .initial, store: PreviewLocalProfileStore())
        let avatar = try jpeg()
        let loading = Task { await model.prepareAvatar { try await pending.load() } }
        await pending.waitUntilStarted()
        model.deactivate()
        await pending.finish(.success(avatar))
        await loading.value
        model.requestDismissal()
        await model.prepareAvatar { avatar }
        #expect(model.avatarJPEG == nil)
        #expect(!model.avatarFailed)
        #expect(!model.shouldDismiss)
        #expect(!model.canSave)
    }

    @Test func removedAvatarIsOnlyADraftUntilExplicitSave() async throws {
        let store = PreviewLocalProfileStore()
        let avatar = try jpeg()
        let original = try await store.save(displayName: "Saved", avatarJPEG: avatar, expectedVersion: 0)
        let draft = LocalProfileEditorModel(snapshot: original, store: store)
        draft.removeAvatar()
        #expect(draft.avatarJPEG == nil)
        #expect(draft.canSave)
        #expect(await store.load() == original)
        draft.requestDismissal()
        #expect(draft.state == .confirmDiscard)
        draft.discard()
        #expect(draft.avatarJPEG == avatar)
        #expect(await store.load() == original)
        let saving = LocalProfileEditorModel(snapshot: original, store: store)
        saving.removeAvatar()
        await saving.save()
        #expect(await store.load().avatarJPEG == nil)
        #expect(await store.load().displayName == "Saved")
    }

    @Test func latePhotoPreparationCannotUndoExplicitRemoval() async throws {
        let pending = SuspendedAvatarPreparation()
        let avatar = try jpeg()
        let model = LocalProfileEditorModel(snapshot: .init(version: 1, displayName: "Saved", avatarJPEG: avatar), store: PreviewLocalProfileStore())
        let loading = Task { await model.prepareAvatar { try await pending.load() } }
        await pending.waitUntilStarted()
        model.removeAvatar()
        await pending.finish(.success(avatar))
        await loading.value
        #expect(model.avatarJPEG == nil)
        #expect(model.state == .editing)
        #expect(model.canSave)
    }

    private func jpeg(red: CGFloat = 0.6) throws -> Data {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: 12, height: 12, bitsPerComponent: 8,
            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(srgbRed: red, green: 0.2, blue: 1 - red, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        let image = try #require(context.makeImage())
        let bytes = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return bytes as Data
    }
}

private enum AvatarPreparationTestError: Error { case failed }

private actor SuspendedAvatarPreparation {
    private var continuation: CheckedContinuation<Data?, Error>?
    private var started = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// Deliberately ignores task cancellation to exercise the editor's stale-result guard.
    func load() async throws -> Data? {
        try await withCheckedThrowingContinuation {
            continuation = $0
            started = true
            for waiter in waiters { waiter.resume() }
            waiters = []
        }
    }

    func waitUntilStarted() async {
        if started { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func finish(_ result: Result<Data?, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}

private actor SuspendedProfileEditorStore: LocalProfileStore {
    private var continuation: CheckedContinuation<LocalProfileSnapshot, Error>?
    private var waiters: [(Int, CheckedContinuation<Void, Never>)] = []
    private(set) var writeCount = 0
    private(set) var expectedVersions: [Int] = []
    private(set) var names: [String] = []

    func load() -> LocalProfileSnapshot { .initial }

    func save(displayName: String, avatarJPEG: Data?, expectedVersion: Int) async throws -> LocalProfileSnapshot {
        writeCount += 1
        expectedVersions.append(expectedVersion)
        names.append(displayName)
        return try await withCheckedThrowingContinuation {
            continuation = $0
            let ready = waiters.filter { $0.0 <= writeCount }
            waiters.removeAll { $0.0 <= writeCount }
            for (_, waiter) in ready { waiter.resume() }
        }
    }

    func waitUntilStarted(_ count: Int = 1) async {
        if writeCount >= count { return }
        await withCheckedContinuation { waiters.append((count, $0)) }
    }

    func finish(_ result: Result<LocalProfileSnapshot, LocalProfileStoreError>) {
        switch result {
        case .success(let snapshot): continuation?.resume(returning: snapshot)
        case .failure(let error): continuation?.resume(throwing: error)
        }
        continuation = nil
    }
}
