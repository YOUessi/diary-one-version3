import Foundation
import Observation

enum DiaryHistoryLoadState: Equatable {
    case idle
    case loading
    case failed
    case exhausted
}

@MainActor
@Observable
final class DiaryPresentationStore {
    private let repository: any DiaryRepository
    private var didStart = false
    private var nextHistoryCursor: String?
    private var hasMoreHistory = true
    private var isRefreshing = false
    private var refreshRequested = false
    private var refreshGeneration = 0

    private(set) var today: DiaryDayVM?
    private(set) var historyDays: [DiaryDayVM] = []
    private(set) var focusedDay: DiaryDayVM?
    private(set) var calendarActivities: [String: DiaryCalendarActivityVM] = [:]
    private(set) var todayID = ""
    private(set) var isInitialLoading = true
    private(set) var initialErrorMessage: String?
    private(set) var historyLoadState: DiaryHistoryLoadState = .idle
    private(set) var scrollTargetID: String?
    private(set) var scrollRequestToken = 0
    private(set) var selectedDayIsLoading = false
    private(set) var selectedDayFailedID: String?
    private var selectionGeneration = 0

    var isCalendarExpanded = false
    var selectedDayID: String?
    var visibleMonthStart = Date()

    init(repository: any DiaryRepository) {
        self.repository = repository
    }

    var visibleDays: [DiaryDayVM] {
        var candidates = historyDays
        if let focusedDay,
           focusedDay.id != todayID,
           !candidates.contains(where: { $0.id == focusedDay.id }) {
            candidates.append(focusedDay)
        }
        candidates.sort { $0.id > $1.id }
        if let today { return [today] + candidates.filter { $0.id != today.id } }
        return candidates
    }

    var canLoadMoreHistory: Bool {
        hasMoreHistory && historyLoadState != .loading && !isRefreshing
    }

    var calendar: MemoryCalendarVM {
        Self.makeCalendar(
            monthStart: visibleMonthStart,
            todayID: todayID,
            selectedDayID: selectedDayID,
            activities: calendarActivities
        )
    }

    var canMoveToNextMonth: Bool {
        guard let todayDate = Self.date(from: todayID) else { return false }
        return visibleMonthStart < Self.monthStart(for: todayDate)
    }

    func start() async {
        guard !didStart else { return }
        didStart = true
        await refresh()
    }

    func refresh() async {
        refreshRequested = true
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshRequested = false
            await refreshSnapshot()
        } while refreshRequested
    }

    private func refreshSnapshot() async {
        // A page captured before this refresh must not reintroduce an old result.
        refreshGeneration &+= 1
        if historyLoadState == .loading {
            historyLoadState = hasMoreHistory ? .idle : .exhausted
        }
        let desiredHistoryCount = max(2, historyDays.count)
        isInitialLoading = today == nil
        initialErrorMessage = nil
        do {
            let overview = try await repository.overview()
            todayID = overview.todayID
            today = overview.today
            calendarActivities = overview.calendarActivities
            if selectedDayID == nil {
                selectedDayID = overview.todayID
                if let date = Self.date(from: overview.todayID) {
                    visibleMonthStart = Self.monthStart(for: date)
                }
            }
            do {
                try await reloadHistory(upTo: desiredHistoryCount)
            } catch {
                hasMoreHistory = true
                historyLoadState = .failed
            }
            do {
                try await refreshSelectedDay()
            } catch {
                // Keep the last readable day when storage is temporarily unavailable.
                initialErrorMessage = error.localizedDescription
            }
        } catch {
            initialErrorMessage = error.localizedDescription
        }
        isInitialLoading = false
    }

    func loadNextHistoryPage() async {
        guard canLoadMoreHistory else { return }
        let generation = refreshGeneration
        historyLoadState = .loading
        do {
            let page = try await repository.history(before: nextHistoryCursor, limit: 2)
            guard generation == refreshGeneration else { return }
            appendUnique(page.days)
            nextHistoryCursor = page.nextCursor
            hasMoreHistory = page.nextCursor != nil
            historyLoadState = hasMoreHistory ? .idle : .exhausted
        } catch {
            guard generation == refreshGeneration else { return }
            historyLoadState = .failed
        }
    }

    func retryHistory() async {
        guard historyLoadState == .failed else { return }
        historyLoadState = .idle
        await loadNextHistoryPage()
    }

    func toggleCalendar() {
        isCalendarExpanded.toggle()
    }

    func moveMonth(by value: Int) {
        guard value != 0 else { return }
        if value > 0 && !canMoveToNextMonth { return }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = .current
        if let next = calendar.date(byAdding: .month, value: value, to: visibleMonthStart) {
            visibleMonthStart = Self.monthStart(for: next)
        }
    }

    func selectDay(_ id: String) async {
        guard let selectedDate = Self.date(from: id),
              let todayDate = Self.date(from: todayID),
              selectedDate <= todayDate else { return }
        selectionGeneration &+= 1
        let selection = selectionGeneration
        let previousSelection = focusedDay?.id ?? todayID
        selectedDayID = id
        selectedDayFailedID = nil
        selectedDayIsLoading = true
        defer { if selection == selectionGeneration { selectedDayIsLoading = false } }
        isCalendarExpanded = false
        if id == todayID {
            focusedDay = nil
        } else if let loaded = historyDays.first(where: { $0.id == id }) {
            focusedDay = loaded
        } else {
            do {
                let day = try await repository.day(id: id) ?? emptyPastDay(id: id)
                guard selection == selectionGeneration else { return }
                focusedDay = day
            } catch {
                guard selection == selectionGeneration else { return }
                selectedDayID = previousSelection
                selectedDayFailedID = id
                return
            }
        }
        scrollTargetID = id
        scrollRequestToken &+= 1
    }

    private func reloadHistory(upTo desiredCount: Int) async throws {
        var loaded: [DiaryDayVM] = []
        var cursor: String?
        var next: String?
        repeat {
            let page = try await repository.history(before: cursor, limit: 2)
            for day in page.days where !loaded.contains(where: { $0.id == day.id }) {
                loaded.append(day)
            }
            next = page.nextCursor
            cursor = page.nextCursor
        } while loaded.count < desiredCount && next != nil
        historyDays = loaded.sorted { $0.id > $1.id }
        nextHistoryCursor = next
        hasMoreHistory = next != nil
        historyLoadState = hasMoreHistory ? .idle : .exhausted
    }

    private func refreshSelectedDay() async throws {
        guard let id = selectedDayID, id != todayID else {
            focusedDay = nil
            return
        }
        if let loaded = historyDays.first(where: { $0.id == id }) {
            focusedDay = loaded
            return
        }
        let refreshed = try await repository.day(id: id) ?? emptyPastDay(id: id)
        guard selectedDayID == id else { return }
        focusedDay = refreshed
    }

    private func appendUnique(_ days: [DiaryDayVM]) {
        for day in days where !historyDays.contains(where: { $0.id == day.id }) {
            historyDays.append(day)
        }
        historyDays.sort { $0.id > $1.id }
    }

    private func emptyPastDay(id: String) -> DiaryDayVM {
        let date = Self.date(from: id)
        let heading = date.map(Self.weekdayFormatter.string) ?? "Day"
        let label = date.map(Self.dayFormatter.string) ?? id
        return DiaryDayVM(
            id: id,
            heading: heading,
            dateLabel: label,
            canShare: false,
            presentationState: .emptyPastDay,
            items: []
        )
    }

    private static func makeCalendar(
        monthStart: Date,
        todayID: String,
        selectedDayID: String?,
        activities: [String: DiaryCalendarActivityVM]
    ) -> MemoryCalendarVM {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = .current
        let dayRange = calendar.range(of: .day, in: .month, for: monthStart) ?? 1..<2
        let weekday = calendar.component(.weekday, from: monthStart)
        let leadingBlankCount = (weekday + 5) % 7
        let monthComponents = calendar.dateComponents([.year, .month], from: monthStart)
        let todayDate = date(from: todayID)
        let days = dayRange.compactMap { day -> MemoryCalendarDayVM? in
            guard let date = calendar.date(from: DateComponents(
                year: monthComponents.year,
                month: monthComponents.month,
                day: day
            )) else { return nil }
            let id = dayIDFormatter.string(from: date)
            let activity = activities[id]
            return MemoryCalendarDayVM(
                id: id,
                day: day,
                hasMemory: activity == .memory,
                isToday: id == todayID,
                isPreparing: activity == .preparing,
                isSelected: id == selectedDayID,
                isFuture: todayDate.map { date > $0 } ?? false
            )
        }
        return MemoryCalendarVM(
            monthLabel: monthFormatter.string(from: monthStart),
            leadingBlankCount: leadingBlankCount,
            days: days
        )
    }

    private static func monthStart(for date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = .current
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? date
    }

    private static func date(from id: String) -> Date? {
        dayIDFormatter.date(from: id)
    }

    private static let dayIDFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMMM yyyy"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "EEEE"
        return formatter
    }()
}
