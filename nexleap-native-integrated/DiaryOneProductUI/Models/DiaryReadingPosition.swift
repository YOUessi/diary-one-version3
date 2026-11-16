import Foundation

/// A diary day is a civil date from its archive, never an instant converted to
/// the phone's current time zone. This keeps header labels stable when travelling.
enum DiaryReadingPosition {
    static let readingInset: CGFloat = 20

    static func readingLine(headerHeight: CGFloat) -> CGFloat { headerHeight + readingInset }

    static func date(for id: String) -> Date? {
        let bytes = Array(id.utf8)
        guard bytes.count == 10, bytes[4] == 45, bytes[7] == 45,
              bytes.enumerated().allSatisfy({ index, byte in
                  index == 4 || index == 7 || (48...57).contains(byte)
              }) else { return nil }
        let fields = id.split(separator: "-").compactMap { Int($0) }
        guard fields.count == 3, (1...9999).contains(fields[0]),
              (1...12).contains(fields[1]), (1...31).contains(fields[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = DateComponents(year: fields[0], month: fields[1], day: fields[2], hour: 12)
        guard let date = calendar.date(from: components),
              calendar.component(.year, from: date) == fields[0],
              calendar.component(.month, from: date) == fields[1],
              calendar.component(.day, from: date) == fields[2] else { return nil }
        return date
    }

    static func labels(for id: String, locale: Locale) -> (date: String, detail: String)? {
        guard let date = date(for: id) else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        let dateLabel = formatter.string(from: date)
        formatter.setLocalizedDateFormatFromTemplate("EEEE")
        let weekday = formatter.string(from: date)
        formatter.dateFormat = "yyyy"
        return (dateLabel, "\(weekday) · \(formatter.string(from: date))")
    }

    static func activeDay(orderedIDs: [String], sectionMinY: [String: CGFloat], readingLine: CGFloat,
                          contentBottom: CGFloat?, contentHeight: CGFloat?, viewportHeight: CGFloat,
                          fallback: String?) -> String? {
        guard !orderedIDs.isEmpty else { return fallback }
        let visibleContentHeight = max(0, viewportHeight - readingLine)
        if let contentHeight, contentHeight.isFinite, contentHeight > 0, visibleContentHeight > 0 {
            if contentHeight <= visibleContentHeight + 1 {
                // When everything fits, a visible bottom is not a scroll event.
                // Preserve an explicit calendar selection instead of replacing
                // it with the last day on the initial geometry update.
                if let fallback, orderedIDs.contains(fallback) { return fallback }
            } else if let contentBottom, contentBottom.isFinite,
                      contentBottom > 0, contentBottom <= viewportHeight + 1 {
                // A short final section may never cross the reading line, but
                // it becomes the current day at the actual scrollable bottom.
                return orderedIDs.last
            }
        }
        let crossed = orderedIDs.filter { id in sectionMinY[id].map { $0 <= readingLine } ?? false }
        if let last = crossed.last { return last }
        return orderedIDs.first(where: { sectionMinY[$0] != nil }) ?? fallback ?? orderedIDs.first
    }

    static func calendar(for id: String, todayID: String, readingID: String,
                         activities: [String: DiaryCalendarActivityVM], locale: Locale) -> MemoryCalendarVM? {
        guard let date = date(for: id) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = calendar.dateComponents([.year, .month], from: date)
        guard let first = calendar.date(from: components), let range = calendar.range(of: .day, in: .month, for: first),
              let year = components.year, let month = components.month else { return nil }
        let days = range.map { day in
            let dayID = String(format: "%04d-%02d-%02d", year, month, day)
            return MemoryCalendarDayVM(id: dayID, day: day, hasMemory: activities[dayID] == .memory,
                                       isToday: dayID == todayID, isPreparing: activities[dayID] == .preparing,
                                       isSelected: dayID == readingID, isFuture: !todayID.isEmpty && dayID > todayID)
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return MemoryCalendarVM(monthLabel: formatter.string(from: first),
                                leadingBlankCount: (calendar.component(.weekday, from: first) + 5) % 7, days: days)
    }
}
