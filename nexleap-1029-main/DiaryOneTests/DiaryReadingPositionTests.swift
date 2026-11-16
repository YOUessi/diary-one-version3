import Foundation
import Testing
@testable import DiaryOneInternal

struct DiaryReadingPositionTests {
    @Test func readingLineChoosesLastCrossedDayNotLargestCard() {
        #expect(DiaryReadingPosition.activeDay(orderedIDs: ["A", "B", "C"], sectionMinY: ["A": -900, "B": 120, "C": 600],
            readingLine: 124, contentBottom: 1200, contentHeight: 2100, viewportHeight: 700, fallback: "A") == "B")
    }
    @Test func shortLastDayWinsAtAbsoluteBottom() {
        #expect(DiaryReadingPosition.activeDay(orderedIDs: ["A", "B"], sectionMinY: ["A": -10, "B": 600],
            readingLine: 124, contentBottom: 700, contentHeight: 710, viewportHeight: 700, fallback: "A") == "B")
    }
    @Test func feedShorterThanViewportDoesNotJumpToLastDay() {
        #expect(DiaryReadingPosition.activeDay(orderedIDs: ["A", "B"], sectionMinY: ["A": 124, "B": 300],
            readingLine: 124, contentBottom: 500, contentHeight: 376, viewportHeight: 700, fallback: "A") == "A")
    }
    @Test func exactlyFittingFeedDoesNotTreatVisibleBottomAsScrolling() {
        #expect(DiaryReadingPosition.activeDay(orderedIDs: ["A", "B"], sectionMinY: ["A": 124, "B": 500],
            readingLine: 124, contentBottom: 700, contentHeight: 576, viewportHeight: 700, fallback: "A") == "A")
    }
    @Test func nonScrollableFeedKeepsExplicitCalendarSelection() {
        #expect(DiaryReadingPosition.activeDay(orderedIDs: ["A", "B"], sectionMinY: ["A": 124, "B": 300],
            readingLine: 124, contentBottom: 500, contentHeight: 376, viewportHeight: 700, fallback: "B") == "B")
    }
    @Test func unmeasuredContentCannotTriggerLastDayShortcut() {
        #expect(DiaryReadingPosition.activeDay(orderedIDs: ["A", "B"], sectionMinY: ["A": 124, "B": 300],
            readingLine: 124, contentBottom: 500, contentHeight: nil, viewportHeight: 700, fallback: "A") == "A")
    }
    @Test func shortFeedWithoutValidSelectionUsesFirstVisibleDay() {
        #expect(DiaryReadingPosition.activeDay(orderedIDs: ["A", "B"], sectionMinY: ["A": 124, "B": 300],
            readingLine: 124, contentBottom: 500, contentHeight: 376, viewportHeight: 700, fallback: "missing") == "A")
    }
    @Test func readingGutterMatchesNativeScrollInsetForAnyHeaderHeight() {
        #expect(DiaryReadingPosition.readingInset == 20)
        #expect(DiaryReadingPosition.readingLine(headerHeight: 104) == 124)
        #expect(DiaryReadingPosition.readingLine(headerHeight: 160) == 180)
    }
    @Test func selectedSectionAlignedToReadingInsetBecomesCurrentDay() {
        let line = DiaryReadingPosition.readingLine(headerHeight: 104)
        #expect(DiaryReadingPosition.activeDay(orderedIDs: ["A", "B", "C"], sectionMinY: ["A": -700, "B": line, "C": 600],
            readingLine: line, contentBottom: 1200, contentHeight: 1900, viewportHeight: 700, fallback: "A") == "B")
    }
    @Test func invalidCivilDatesAreNotNormalizedIntoAnotherDay() {
        #expect(DiaryReadingPosition.date(for: "2026-02-30") == nil)
        #expect(DiaryReadingPosition.date(for: "2026-13-01") == nil)
        #expect(DiaryReadingPosition.date(for: "2028-02-29") != nil)
    }
    @Test(arguments: ["2026-x-08-16", "2026-8-16", "2026--08-16", "2026-08-16 ", "2026-08-16T00:00:00Z", "", "２０２６-08-16"])
    func malformedCivilIDsAreRejected(_ id: String) {
        #expect(DiaryReadingPosition.date(for: id) == nil)
    }
    @Test func headerUsesArchivedCivilDateAndChosenLanguage() {
        let english = DiaryReadingPosition.labels(for: "2026-08-16", locale: Locale(identifier: "en_US"))
        #expect(english?.date == "Aug 16")
        #expect(english?.detail == "Sunday · 2026")
        let chinese = DiaryReadingPosition.labels(for: "2026-08-16", locale: Locale(identifier: "zh_Hans_CN"))
        #expect(chinese?.date == "8月16日")
    }
    @Test func miniatureUsesSamePresenceAndIndependentTodayReadingStates() throws {
        let model = try #require(DiaryReadingPosition.calendar(for: "2026-08-16", todayID: "2026-08-20", readingID: "2026-08-16",
            activities: ["2026-08-16": .memory, "2026-08-17": .preparing], locale: Locale(identifier: "en_US")))
        #expect(model.days.count == 31)
        #expect(model.leadingBlankCount == 5)
        #expect(model.days[15].hasMemory && model.days[15].isSelected && !model.days[15].isToday)
        #expect(model.days[16].isPreparing && !model.days[16].hasMemory)
        #expect(model.days[19].isToday && !model.days[19].isFuture)
        #expect(model.days[20].isFuture)
    }
}
