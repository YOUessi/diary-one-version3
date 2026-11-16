import Foundation
import Testing
@testable import DiaryOneInternal

@MainActor
struct Build2BEditorTests {
    private let key = MemoryReference(dayID: "day", resultID: "result", revisionID: "revision", chapterID: "chapter")

    @Test func whitespaceCannotSaveButAnUnchangedExistingNoteCan() {
        let store = PreviewUserStoryStore()
        let empty = UserStoryEditorModel(reference: key, snapshot: .empty, store: store)
        empty.text = " \n "
        #expect(!empty.canSave)
        let existing = UserStoryEditorModel(reference: key, snapshot: .init(version: 1, text: "Saved"), store: store)
        #expect(existing.canSave)
        #expect(!existing.isDirty)
        existing.requestDismissal()
        #expect(existing.shouldDismiss)
    }

    @Test func dirtyDismissalNeverAutosavesAndKeepEditingPreservesExactText() async throws {
        let store = PreviewUserStoryStore()
        let model = UserStoryEditorModel(reference: key, snapshot: .empty, store: store)
        model.text = "  A thought\n中文 🎈"
        model.requestDismissal()
        #expect(model.state == .confirmDiscard)
        #expect(!model.shouldDismiss)
        model.keepEditing()
        #expect(model.text == "  A thought\n中文 🎈")
        #expect(await store.load(for: key) == .empty)
        model.requestDismissal()
        model.discard()
        #expect(model.shouldDismiss)
        #expect(await store.load(for: key) == .empty)
    }

    @Test func repeatedSaveAndDismissDuringWriteAreBlocked() async {
        let store = SuspendedNoteStore()
        let model = UserStoryEditorModel(reference: key, snapshot: .empty, store: store)
        model.text = "Input"
        let saving = Task { await model.save() }
        await store.waitUntilStarted()
        await model.save()
        model.requestDismissal()
        model.requestRemoval()
        #expect(model.state == .saving)
        #expect(!model.shouldDismiss)
        #expect(await store.writeCount == 1)
        await store.finish(.success(.init(version: 1, text: "Input")))
        await saving.value
        #expect(model.savedSnapshot?.text == "Input")
        #expect(model.shouldDismiss)
    }

    @Test func saveFailureKeepsExactRAMTextAndConflictNeverRebases() async throws {
        let store = PreviewUserStoryStore()
        _ = try await store.save("Newer saved", for: key, expectedVersion: 0)
        let model = UserStoryEditorModel(reference: key, snapshot: .empty, store: store)
        model.text = "  unsaved\ntext "
        await model.save()
        #expect(model.state == .saveFailed)
        #expect(model.failureIsConflict)
        #expect(model.text == "  unsaved\ntext ")
        await model.save() // Explicit retry still cannot overwrite another revision.
        #expect(await store.load(for: key).text == "Newer saved")
    }

    @Test func removeHasSeparateConfirmationAndNeverTreatsBlankSaveAsDeletion() async throws {
        let store = PreviewUserStoryStore()
        let snapshot = try await store.save("Saved", for: key, expectedVersion: 0)
        let model = UserStoryEditorModel(reference: key, snapshot: snapshot, store: store)
        model.text = ""
        #expect(!model.canSave)
        model.requestRemoval()
        model.keepEditing()
        #expect(await store.load(for: key).text == "Saved")
        model.requestRemoval()
        await model.remove()
        #expect(model.shouldDismiss)
        #expect(model.savedSnapshot?.text == nil)
        #expect(model.savedSnapshot?.version == 2)
    }

    @Test func lateWriteOutcomeDoesNotUpdateDeactivatedEditor() async {
        let store = SuspendedNoteStore()
        let model = UserStoryEditorModel(reference: key, snapshot: .empty, store: store)
        model.text = "Original identity"
        let saving = Task { await model.save() }
        await store.waitUntilStarted()
        model.deactivate()
        await store.finish(.success(.init(version: 1, text: "Original identity")))
        await saving.value
        #expect(model.savedSnapshot == nil)
        #expect(!model.shouldDismiss)
    }

    @Test func failedRemovalKeepsSavedNoteAndRAMEdits() async {
        let store = SuspendedNoteStore()
        let model = UserStoryEditorModel(reference: key, snapshot: .init(version: 1, text: "Saved"), store: store)
        model.text = "Unsaved"
        model.requestRemoval()
        let removing = Task { await model.remove() }
        await store.waitUntilStarted()
        await model.remove()
        model.requestDismissal()
        #expect(model.isBusy)
        #expect(await store.writeCount == 1)
        await store.finish(.failure(.inaccessible))
        await removing.value
        #expect(model.state == .removeFailed)
        #expect(model.original.text == "Saved")
        #expect(model.text == "Unsaved")
        model.keepEditing()
        #expect(model.text == "Unsaved")
    }
}

private actor SuspendedNoteStore: UserStoryStore {
    private var continuation: CheckedContinuation<UserStorySnapshot, Error>?
    private var startedWaiters: [CheckedContinuation<Void, Never>] = []
    private(set) var writeCount = 0
    func load(for reference: MemoryReference) -> UserStorySnapshot { .empty }
    func save(_ text: String, for reference: MemoryReference, expectedVersion: Int) async throws -> UserStorySnapshot {
        try await suspend()
    }
    func remove(for reference: MemoryReference, expectedVersion: Int) async throws -> UserStorySnapshot {
        try await suspend()
    }
    func waitUntilStarted() async {
        if writeCount > 0 { return }
        await withCheckedContinuation { startedWaiters.append($0) }
    }
    private func suspend() async throws -> UserStorySnapshot {
        writeCount += 1
        return try await withCheckedThrowingContinuation {
            continuation = $0
            for waiter in startedWaiters { waiter.resume() }
            startedWaiters = []
        }
    }
    func finish(_ result: Result<UserStorySnapshot, UserStoryStoreError>) {
        switch result {
        case .success(let value): continuation?.resume(returning: value)
        case .failure(let error): continuation?.resume(throwing: error)
        }
        continuation = nil
    }
}
