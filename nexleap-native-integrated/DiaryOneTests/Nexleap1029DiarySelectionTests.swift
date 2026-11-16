import Foundation
import Testing
@testable import DiaryOneInternal

/// User-visible selection guarantees, exercised with ordered responses rather than sleeps.
@MainActor
struct Nexleap1029DiarySelectionTests {
    @Test func failedSelectionRestoresReadableDayWithoutScrollingToMissingContent() async {
        let repository = SelectionResponseRepository()
        let store = DiaryPresentationStore(repository: repository)
        await store.start()
        await store.selectDay("2026-08-15")
        let readableDay = store.focusedDay
        let scrollToken = store.scrollRequestToken

        let selection = Task { await store.selectDay("2026-08-10") }
        await repository.waitUntilRequested("2026-08-10")
        #expect(store.selectedDayIsLoading)
        #expect(store.focusedDay == readableDay)
        await repository.fail("2026-08-10")
        await selection.value

        #expect(store.selectedDayID == "2026-08-15")
        #expect(store.focusedDay == readableDay)
        #expect(store.selectedDayFailedID == "2026-08-10")
        #expect(!store.selectedDayIsLoading)
        #expect(store.scrollTargetID == "2026-08-15")
        #expect(store.scrollRequestToken == scrollToken)
        #expect(!store.visibleDays.contains { $0.id == "2026-08-10" })
    }

    @Test func retryAfterFailureClearsFailureAndSelectsRecoveredDay() async {
        let repository = SelectionResponseRepository()
        let store = DiaryPresentationStore(repository: repository)
        await store.start()
        let firstAttempt = Task { await store.selectDay("2026-08-10") }
        await repository.waitUntilRequested("2026-08-10")
        await repository.fail("2026-08-10")
        await firstAttempt.value
        #expect(store.selectedDayFailedID == "2026-08-10")

        let retry = Task { await store.selectDay("2026-08-10") }
        await repository.waitUntilRequested("2026-08-10")
        #expect(store.selectedDayFailedID == nil)
        #expect(store.selectedDayIsLoading)
        let recovered = selectionFixtureDay("2026-08-10")
        await repository.succeed("2026-08-10", day: recovered)
        await retry.value

        #expect(store.selectedDayID == recovered.id)
        #expect(store.focusedDay == recovered)
        #expect(store.selectedDayFailedID == nil)
        #expect(!store.selectedDayIsLoading)
        #expect(store.scrollTargetID == recovered.id)
        #expect(store.scrollRequestToken == 1)
    }

    @Test func olderSuccessfulResponseCannotReplaceNewerSelection() async {
        let repository = SelectionResponseRepository()
        let store = DiaryPresentationStore(repository: repository)
        await store.start()
        let older = Task { await store.selectDay("2026-08-10") }
        await repository.waitUntilRequested("2026-08-10")
        let newer = Task { await store.selectDay("2026-08-11") }
        await repository.waitUntilRequested("2026-08-11")
        let selected = selectionFixtureDay("2026-08-11")
        await repository.succeed(selected.id, day: selected)
        await newer.value
        let scrollToken = store.scrollRequestToken
        await repository.succeed("2026-08-10", day: selectionFixtureDay("2026-08-10"))
        await older.value

        #expect(store.selectedDayID == selected.id)
        #expect(store.focusedDay == selected)
        #expect(store.scrollTargetID == selected.id)
        #expect(store.scrollRequestToken == scrollToken)
        #expect(store.selectedDayFailedID == nil)
        #expect(!store.selectedDayIsLoading)
    }

    @Test func staleFailureDoesNotCancelNewSelectionLoadingState() async {
        let repository = SelectionResponseRepository()
        let store = DiaryPresentationStore(repository: repository)
        await store.start()
        let older = Task { await store.selectDay("2026-08-10") }
        await repository.waitUntilRequested("2026-08-10")
        let newer = Task { await store.selectDay("2026-08-11") }
        await repository.waitUntilRequested("2026-08-11")
        await repository.fail("2026-08-10")
        await older.value

        #expect(store.selectedDayID == "2026-08-11")
        #expect(store.selectedDayIsLoading)
        #expect(store.selectedDayFailedID == nil)
        #expect(store.scrollRequestToken == 0)
        await repository.succeed("2026-08-11", day: selectionFixtureDay("2026-08-11"))
        await newer.value
        #expect(store.focusedDay?.id == "2026-08-11")
        #expect(!store.selectedDayIsLoading)
    }

    @Test func newestFailureRestoresLastReadableDayNotAnotherPendingSelection() async {
        let repository = SelectionResponseRepository()
        let store = DiaryPresentationStore(repository: repository)
        await store.start()
        await store.selectDay("2026-08-15")
        let readableDay = store.focusedDay
        let scrollToken = store.scrollRequestToken
        let older = Task { await store.selectDay("2026-08-10") }
        await repository.waitUntilRequested("2026-08-10")
        let newer = Task { await store.selectDay("2026-08-11") }
        await repository.waitUntilRequested("2026-08-11")
        await repository.fail("2026-08-11")
        await newer.value

        #expect(store.selectedDayID == "2026-08-15")
        #expect(store.focusedDay == readableDay)
        #expect(store.selectedDayFailedID == "2026-08-11")
        #expect(!store.selectedDayIsLoading)
        await repository.succeed("2026-08-10", day: selectionFixtureDay("2026-08-10"))
        await older.value
        #expect(store.selectedDayID == "2026-08-15")
        #expect(store.focusedDay == readableDay)
        #expect(store.scrollRequestToken == scrollToken)
    }

    @Test func returningToTodaySupersedesAnInFlightOlderDay() async {
        let repository = SelectionResponseRepository()
        let store = DiaryPresentationStore(repository: repository)
        await store.start()
        let older = Task { await store.selectDay("2026-08-10") }
        await repository.waitUntilRequested("2026-08-10")
        await store.selectDay("2026-08-16")
        let scrollToken = store.scrollRequestToken
        #expect(!store.selectedDayIsLoading)
        await repository.succeed("2026-08-10", day: selectionFixtureDay("2026-08-10"))
        await older.value

        #expect(store.selectedDayID == "2026-08-16")
        #expect(store.focusedDay == nil)
        #expect(store.scrollTargetID == "2026-08-16")
        #expect(store.scrollRequestToken == scrollToken)
        #expect(store.selectedDayFailedID == nil)
        #expect(!store.selectedDayIsLoading)
    }

    @Test func failedRapidSelectionFromTodayRestoresTodayInsteadOfNil() async {
        let repository = SelectionResponseRepository()
        let store = DiaryPresentationStore(repository: repository)
        await store.start()
        let readableToday = store.today
        let older = Task { await store.selectDay("2026-08-10") }
        await repository.waitUntilRequested("2026-08-10")
        let newer = Task { await store.selectDay("2026-08-11") }
        await repository.waitUntilRequested("2026-08-11")
        await repository.fail("2026-08-11")
        await newer.value

        #expect(store.selectedDayID == "2026-08-16")
        #expect(store.today == readableToday)
        #expect(store.focusedDay == nil)
        #expect(store.selectedDayFailedID == "2026-08-11")
        #expect(!store.selectedDayIsLoading)
        await repository.succeed("2026-08-10", day: selectionFixtureDay("2026-08-10"))
        await older.value
        #expect(store.selectedDayID == "2026-08-16")
        #expect(store.today == readableToday)
        #expect(store.focusedDay == nil)
        #expect(store.scrollRequestToken == 0)
    }
}

private actor SelectionResponseRepository: DiaryRepository {
    private var pending: [String: CheckedContinuation<DiaryDayVM?, Error>] = [:]
    private var observers: [String: [CheckedContinuation<Void, Never>]] = [:]

    func overview() async throws -> DiaryOverviewVM {
        DiaryOverviewVM(todayID: "2026-08-16", today: selectionFixtureDay("2026-08-16"),
                        calendarActivities: ["2026-08-16": .memory, "2026-08-15": .memory])
    }

    func history(before cursor: String?, limit: Int) async throws -> DiaryHistoryPageVM {
        DiaryHistoryPageVM(days: [selectionFixtureDay("2026-08-15")], nextCursor: nil)
    }

    func day(id: String) async throws -> DiaryDayVM? {
        try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            for observer in observers.removeValue(forKey: id) ?? [] { observer.resume() }
        }
    }

    func waitUntilRequested(_ id: String) async {
        guard pending[id] == nil else { return }
        await withCheckedContinuation { observers[id, default: []].append($0) }
    }

    func succeed(_ id: String, day: DiaryDayVM?) {
        pending.removeValue(forKey: id)?.resume(returning: day)
    }

    func fail(_ id: String) {
        pending.removeValue(forKey: id)?.resume(throwing: SelectionFixtureError.temporarilyUnavailable)
    }
}

private enum SelectionFixtureError: Error { case temporarilyUnavailable }

private func selectionFixtureDay(_ id: String) -> DiaryDayVM {
    DiaryDayVM(id: id, heading: "Fixture day", dateLabel: id, canShare: false,
               items: [.chapter(ChapterSummaryVM(id: "selection-\(id)", timeLabel: "Morning",
                                                title: "A quiet walk", tags: [],
                                                story: "There was time to notice the streets."))])
}
