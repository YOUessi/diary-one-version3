import Foundation
import Testing
@testable import DiaryOneInternal

@MainActor
struct Build2DiaryRefreshTests {
    @Test func refreshingAnOlderSelectedDayReplacesItsPreviousResult() async throws {
        let repository = RefreshTestRepository()
        let store = DiaryPresentationStore(repository: repository)
        await store.start()
        await store.selectDay("2026-08-29")
        #expect(store.historyDays.count == 2)
        #expect(store.focusedDay?.items.first?.id == "small-memory-original-2026-08-29")

        await repository.replaceDay("2026-08-29", revision: "regenerated")
        await store.refresh()

        let selected = try #require(store.visibleDays.first { $0.id == "2026-08-29" })
        #expect(selected.items.first?.id == "small-memory-regenerated-2026-08-29")
        #expect(store.visibleDays.filter { $0.id == selected.id }.count == 1)
        #expect(store.historyDays.count == 2)
    }

    @Test(arguments: ["2026-09-01", "2026-08-29"])
    func refreshingADeletedSelectedDayRemovesItsOldContent(_ selectedID: String) async throws {
        let repository = RefreshTestRepository()
        let store = DiaryPresentationStore(repository: repository)
        await store.start()
        await store.selectDay(selectedID)
        #expect(store.focusedDay?.items.isEmpty == false)

        await repository.removeDay(selectedID)
        await store.refresh()

        let selected = try #require(store.visibleDays.first { $0.id == selectedID })
        #expect(selected.presentationState == .emptyPastDay)
        #expect(selected.items.isEmpty)
        #expect(store.calendarActivities[selectedID] == nil)
        #expect(store.visibleDays.filter { $0.id == selectedID }.count == 1)
    }

    @Test func aDataChangeDuringAnExistingRefreshIsNotDropped() async {
        let repository = RefreshTestRepository()
        let store = DiaryPresentationStore(repository: repository)
        await store.start()
        await repository.pauseNextOverview()

        let inFlightRefresh = Task { await store.refresh() }
        await repository.waitUntilOverviewIsPaused()
        await repository.replaceDay("2026-09-02", revision: "regenerated")
        await store.refresh()
        await repository.resumeOverview()
        await inFlightRefresh.value

        #expect(store.today?.items.first?.id == "small-memory-regenerated-2026-09-02")
        #expect(await repository.overviewCallCount == 3)
    }

    @Test func selectingAFutureDateCannotChangeTheSelectedDay() async {
        let store = DiaryPresentationStore(repository: RefreshTestRepository())
        await store.start()

        await store.selectDay("2026-09-03")

        #expect(store.selectedDayID == "2026-09-02")
        #expect(store.focusedDay == nil)
        #expect(store.scrollRequestToken == 0)
    }

    @Test func aPageLoadedBeforeRefreshCannotRestoreADeletedResult() async {
        let repository = RefreshTestRepository()
        let store = DiaryPresentationStore(repository: repository)
        await store.start()
        await repository.pauseNextHistory()

        let inFlightPage = Task { await store.loadNextHistoryPage() }
        await repository.waitUntilHistoryIsPaused()
        await repository.removeDay("2026-08-29")
        await store.refresh()
        await repository.resumeHistory()
        await inFlightPage.value

        #expect(store.historyDays.map(\.id) == ["2026-09-01", "2026-08-31"])
        #expect(store.historyLoadState == .exhausted)
        #expect(!store.canLoadMoreHistory)
    }
}

/// Uses only constructed text. Continuations establish ordering without timing sleeps.
private actor RefreshTestRepository: DiaryRepository {
    private var days: [String: DiaryDayVM]
    private var shouldPauseOverview = false
    private var pausedOverview: CheckedContinuation<Void, Never>?
    private var pauseObserver: CheckedContinuation<Void, Never>?
    private var shouldPauseHistory = false
    private var pausedHistory: CheckedContinuation<Void, Never>?
    private var historyPauseObserver: CheckedContinuation<Void, Never>?
    private(set) var overviewCallCount = 0

    init() {
        days = Dictionary(uniqueKeysWithValues:
            ["2026-09-02", "2026-09-01", "2026-08-31", "2026-08-29"].map {
                ($0, refreshTestDay($0, revision: "original"))
            }
        )
    }

    func overview() async throws -> DiaryOverviewVM {
        overviewCallCount += 1
        let snapshot = DiaryOverviewVM(
            todayID: "2026-09-02",
            today: days["2026-09-02"]!,
            calendarActivities: days.mapValues { _ in .memory }
        )
        if shouldPauseOverview {
            shouldPauseOverview = false
            await withCheckedContinuation { continuation in
                pausedOverview = continuation
                pauseObserver?.resume()
                pauseObserver = nil
            }
        }
        return snapshot
    }

    func history(before cursor: String?, limit: Int) async throws -> DiaryHistoryPageVM {
        let candidates = days.values.filter { day in
            day.id < "2026-09-02" && (cursor.map { day.id < $0 } ?? true)
        }.sorted { $0.id > $1.id }
        let page = Array(candidates.prefix(limit))
        let snapshot = DiaryHistoryPageVM(
            days: page,
            nextCursor: candidates.count > page.count ? page.last?.id : nil
        )
        if shouldPauseHistory {
            shouldPauseHistory = false
            await withCheckedContinuation { continuation in
                pausedHistory = continuation
                historyPauseObserver?.resume()
                historyPauseObserver = nil
            }
        }
        return snapshot
    }

    func day(id: String) async throws -> DiaryDayVM? { days[id] }

    func replaceDay(_ id: String, revision: String) {
        days[id] = refreshTestDay(id, revision: revision)
    }

    func removeDay(_ id: String) { days[id] = nil }

    func pauseNextOverview() { shouldPauseOverview = true }

    func waitUntilOverviewIsPaused() async {
        guard pausedOverview == nil else { return }
        await withCheckedContinuation { pauseObserver = $0 }
    }

    func resumeOverview() {
        pausedOverview?.resume()
        pausedOverview = nil
    }

    func pauseNextHistory() { shouldPauseHistory = true }

    func waitUntilHistoryIsPaused() async {
        guard pausedHistory == nil else { return }
        await withCheckedContinuation { historyPauseObserver = $0 }
    }

    func resumeHistory() {
        pausedHistory?.resume()
        pausedHistory = nil
    }
}

private func refreshTestDay(_ id: String, revision: String) -> DiaryDayVM {
    DiaryDayVM(
        id: id,
        heading: id == "2026-09-02" ? "Today" : "Earlier day",
        dateLabel: id,
        canShare: false,
        items: [.smallMemory(SmallMemoryVM(id: "\(revision)-\(id)", text: revision))]
    )
}
