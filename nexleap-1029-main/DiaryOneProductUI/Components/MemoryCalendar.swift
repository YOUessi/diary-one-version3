import SwiftUI

/// Both calendar sizes consume identical day-presence data. Unmarked days
/// remain unknown unless an actual loaded day explicitly confirms emptiness.
struct MemoryCalendar: View {
    let model: MemoryCalendarVM
    let isExpanded: Bool
    let canMoveToNextMonth: Bool
    let onToggle: () -> Void
    let onPreviousMonth: () -> Void
    let onNextMonth: () -> Void
    let onSelectDay: (String) -> Void
    var knownEmptyDayIDs: Set<String> = []
    var isInteractive = true
    @Environment(\.locale) private var locale
    @AccessibilityFocusState private var closeFocused: Bool

    private var cells: [MemoryCalendarDayVM?] { calendarCells(model) }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        if isExpanded {
            expandedCalendar
        } else {
            Button(action: onToggle) {
                HStack {
                    Text(localizedMonthLabel).font(.d1CaptionEmphasis)
                    Spacer()
                    MemoryCalendarMiniature(model: model, knownEmptyDayIDs: knownEmptyDayIDs)
                }
                .frame(minHeight: 60)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("\(localizedMonthLabel) memory calendar"))
            .accessibilityValue("Collapsed. Dates with filled squares contain memories")
            .accessibilityHint("Double tap to expand")
        }
    }

    private var localizedMonthLabel: String {
        guard let id = model.days.first?.id,
              let date = DiaryReadingPosition.date(for: id) else { return model.monthLabel }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return formatter.string(from: date)
    }

    private var weekdays: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return Array(symbols.dropFirst()) + [symbols[0]]
    }

    private var expandedCalendar: some View {
        VStack(spacing: 0) {
            HStack {
                Text(localizedMonthLabel)
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Button(action: onToggle) {
                    Image(systemName: "xmark")
                        .font(.system(size: 18))
                        .d1MinimumTouchTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Collapse calendar")
                .accessibilityIdentifier("diary.calendar.close")
                .accessibilityFocused($closeFocused)
            }
            .frame(minHeight: 44)

            HStack(spacing: 4) {
                Button(action: onPreviousMonth) {
                    Image(systemName: "chevron.left").font(.system(size: 18)).d1MinimumTouchTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous month")
                Spacer(minLength: 0)
                Group {
                    if model.days.filter(\.hasMemory).count == 1 {
                        Text("1 memory day this month")
                    } else {
                        Text("\(model.days.filter(\.hasMemory).count) memory days this month")
                    }
                }
                    .font(.caption)
                    .foregroundStyle(Color.d1TextSecondary)
                    .multilineTextAlignment(.center)
                Spacer(minLength: 0)
                Button(action: onNextMonth) {
                    Image(systemName: "chevron.right").font(.system(size: 18)).d1MinimumTouchTarget()
                }
                .buttonStyle(.plain)
                .disabled(!canMoveToNextMonth)
                .accessibilityLabel("Next month")
            }
            .frame(minHeight: 44)

            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, day in
                    Text(day).font(.caption).foregroundStyle(Color.d1TextSecondary)
                        .frame(height: 28).accessibilityHidden(true)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    expandedCell(day)
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { legendItems }
                VStack(alignment: .leading, spacing: 6) { legendItems }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)

            Text("Only confirmed days are filled. An outline does not mean there were no memories.")
                .font(.subheadline)
                .foregroundStyle(Color.d1TextSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 12)
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .foregroundStyle(Color.d1TextPrimary)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("diary.calendar.expanded")
        .onAppear { if isInteractive { closeFocused = true } }
        .onChange(of: isInteractive) { _, interactive in
            closeFocused = interactive
        }
    }

    @ViewBuilder private var legendItems: some View {
        legend("With memories", fill: .d1TextPrimary)
        legend("No memories", fill: .d1BackgroundSubtle)
        legend("Not provided", fill: .clear)
    }

    private func legend(_ text: LocalizedStringKey, fill: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2)
                .fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.d1BorderSubtle, lineWidth: 0.6)
                    .allowsHitTesting(false).accessibilityHidden(true))
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(text).font(.caption).foregroundStyle(Color.d1TextSecondary)
        }
    }

    @ViewBuilder private func expandedCell(_ day: MemoryCalendarDayVM?) -> some View {
        if let day {
            Button { onSelectDay(day.id) } label: {
                Text(String(day.day))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(day.hasMemory ? Color.d1ButtonInk : Color.d1TextSecondary)
                    .frame(width: 34, height: 36)
                    .background(dayFill(day), in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(day.isPreparing ? Color.d1AccentFill : Color.d1BorderSubtle,
                                    style: StrokeStyle(lineWidth: day.isPreparing ? 1.4 : 0.6, dash: day.isPreparing ? [2, 2] : []))
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    .overlay {
                        if day.isSelected {
                            RoundedRectangle(cornerRadius: 10).stroke(Color.d1AccentFill, lineWidth: 1.3).padding(-3)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if day.isToday {
                            Capsule().fill(day.hasMemory ? Color.d1ButtonInk : Color.d1TextPrimary)
                                .frame(width: 10, height: 1.5).padding(.bottom, 4)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .opacity(day.isFuture ? 0.38 : 1)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(day.isFuture)
            .accessibilityIdentifier("calendar.day." + day.id)
            .accessibilityLabel("Day \(day.day)")
            .accessibilityValue(accessibilityValue(day))
            .accessibilityAddTraits(day.isSelected ? [.isSelected] : [])
        } else {
            Color.clear.frame(height: 44).accessibilityHidden(true)
        }
    }

    private func dayFill(_ day: MemoryCalendarDayVM) -> Color {
        if day.hasMemory { return .d1TextPrimary }
        if knownEmptyDayIDs.contains(day.id) { return .d1BackgroundSubtle }
        return .clear
    }

    private func accessibilityValue(_ day: MemoryCalendarDayVM) -> String {
        var states: [String] = []
        if day.isToday { states.append(String(localized: "Today", locale: locale)) }
        if day.isFuture { states.append(String(localized: "Future date", locale: locale)) }
        if day.isPreparing { states.append(String(localized: "Preparing memories", locale: locale)) }
        else if day.hasMemory { states.append(String(localized: "Contains memories", locale: locale)) }
        else if knownEmptyDayIDs.contains(day.id) { states.append(String(localized: "No memories", locale: locale)) }
        else { states.append(String(localized: "No memory indication", locale: locale)) }
        return states.joined(separator: ", ")
    }
}

struct MemoryCalendarMiniature: View {
    let model: MemoryCalendarVM
    var knownEmptyDayIDs: Set<String> = []
    private var cells: [MemoryCalendarDayVM?] { calendarCells(model) }

    var body: some View {
        VStack(spacing: 2.8) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 3.75) {
                    ForEach(0..<7, id: \.self) { column in
                        cell(cells[row * 7 + column])
                    }
                }
            }
        }
        .frame(width: 68, height: 53)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func cell(_ day: MemoryCalendarDayVM?) -> some View {
        if let day {
            Rectangle()
                .fill(day.hasMemory ? Color.d1TextPrimary :
                      knownEmptyDayIDs.contains(day.id) ? Color.d1BackgroundSubtle : Color.clear)
                .overlay(Rectangle().stroke(day.isSelected || day.isPreparing ? Color.d1AccentFill : Color.d1BorderSubtle,
                                           style: StrokeStyle(lineWidth: day.isSelected ? 1 : 0.6, dash: day.isPreparing ? [1, 1] : [])))
                .frame(width: 6.5, height: 6.5)
                .opacity(day.isFuture ? 0.45 : 1)
        } else {
            Color.clear.frame(width: 6.5, height: 6.5)
        }
    }
}

private func calendarCells(_ model: MemoryCalendarVM) -> [MemoryCalendarDayVM?] {
    let leading = Array<MemoryCalendarDayVM?>(repeating: nil, count: min(6, max(0, model.leadingBlankCount)))
    let occupied = model.days.prefix(31).map(Optional.some)
    return Array((leading + occupied + Array<MemoryCalendarDayVM?>(repeating: nil, count: 42)).prefix(42))
}
