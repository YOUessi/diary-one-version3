import SwiftUI

private struct DiarySectionPositionPreference: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
private struct DiaryContentBoundsPreference: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() }
}
private struct DiaryHeaderHeightPreference: PreferenceKey {
    static let defaultValue: CGFloat = 104
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
private struct DiaryCalendarSourcePreference: PreferenceKey {
    static let defaultValue = CGRect.zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}
private struct DiaryCalendarHeightPreference: PreferenceKey {
    static let defaultValue: CGFloat = 520
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct DiaryHomeView: View {
    let store: DiaryPresentationStore
    let onSearch: () -> Void
    var importStatus: LifeImportStatus? = nil
    var onImportDetails: (() -> Void)? = nil
    var onCalendarPresentationChanged: ((Bool) -> Void)? = nil
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.demoLibrary) private var demoLibrary
    @State private var mediaSelection: NexleapMediaSelection?
    @State private var homeVisible = false
    @State private var homeLoops = ChapterLoopCoordinator()
    @ScaledMetric(relativeTo: .title2) private var readingDateSize: CGFloat = 28
    @State private var readingDayID: String?
    @State private var sectionPositions: [String: CGFloat] = [:]
    @State private var contentBounds: CGRect?
    @State private var headerHeight: CGFloat = 104
    @State private var calendarSource = CGRect.zero
    @State private var calendarHeight: CGFloat = 520
    @State private var calendarOverlayVisible = false
    @State private var calendarShellExpanded = false
    @State private var calendarContentsVisible = false
    @AccessibilityFocusState private var calendarEntryFocused: Bool

    private var readingID: String { readingDayID ?? store.selectedDayID ?? store.todayID }
    private var language: D1AppLanguage { locale.language.languageCode?.identifier == "zh" ? .simplifiedChinese : .english }
    private var knownEmptyDayIDs: Set<String> {
        Set(store.visibleDays.filter {
            [.zeroCurated, .noRecordings, .emptyPastDay].contains($0.presentationState) && $0.items.isEmpty
        }.map(\.id))
    }
    private var miniatureModel: MemoryCalendarVM {
        DiaryReadingPosition.calendar(for: readingID, todayID: store.todayID, readingID: readingID,
                                      activities: store.calendarActivities, locale: locale) ?? store.calendar
    }
    private var expandedModel: MemoryCalendarVM {
        DiaryReadingPosition.calendar(for: store.calendar.days.first?.id ?? readingID,
                                      todayID: store.todayID, readingID: readingID,
                                      activities: store.calendarActivities, locale: locale) ?? store.calendar
    }

    var body: some View {
        GeometryReader { viewport in
            ZStack(alignment: .topLeading) {
                VStack(spacing: DiaryReadingPosition.readingInset) {
                    fixedHeader
                    diaryScroll(viewportHeight: max(0, viewport.size.height - headerHeight),
                                playbackViewport: CGRect(x: viewport.frame(in: .global).minX,
                                    y: viewport.frame(in: .global).minY + headerHeight,
                                    width: viewport.size.width, height: max(0, viewport.size.height - headerHeight)))
                }
                    .d1BackdropBlur(active: calendarShellExpanded || mediaSelection != nil)
                    .allowsHitTesting(!calendarOverlayVisible && mediaSelection == nil)
                    .accessibilityHidden(calendarOverlayVisible || mediaSelection != nil)
                if calendarOverlayVisible {
                    calendarOverlay(in: viewport.size)
                        .zIndex(10)
                }
                if let mediaSelection {
                    NexleapMediaOverlay(selection: mediaSelection, viewport: viewport.frame(in: .global)) { self.mediaSelection = nil }
                        .zIndex(11)
                }
            }
            .coordinateSpace(name: "diary.viewport")
            .onPreferenceChange(DiarySectionPositionPreference.self) { positions in
                sectionPositions = positions
                updateReadingPosition(viewportHeight: viewport.size.height)
            }
            .onPreferenceChange(DiaryContentBoundsPreference.self) { bounds in
                contentBounds = bounds
                updateReadingPosition(viewportHeight: viewport.size.height)
            }
            .onPreferenceChange(DiaryHeaderHeightPreference.self) { headerHeight = $0 }
            .onPreferenceChange(DiaryCalendarSourcePreference.self) { calendarSource = $0 }
            .onPreferenceChange(DiaryCalendarHeightPreference.self) { calendarHeight = $0 }
        }
        .d1ScreenBackground()
        .environment(\.chapterLoopCoordinator, homeLoops)
        .onAppear { homeVisible = true }
        // GeometryReader has no native accessibility container of its own.
        // Without this boundary, its identifier replaces the safe-area header
        // children's identifiers (logo, search and calendar) on iOS.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(D1AccessibilityID.diaryScreen)
        .onChange(of: calendarOverlayVisible) { _, visible in onCalendarPresentationChanged?(visible) }
        .onChange(of: mediaSelection?.id) { _, id in onCalendarPresentationChanged?(id != nil || calendarOverlayVisible) }
        .task(id: store.isCalendarExpanded) { await animateCalendar(isOpening: store.isCalendarExpanded) }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { resetCalendar() }
        }
        .onDisappear { homeVisible = false; resetCalendar(); onCalendarPresentationChanged?(false) }
    }

    private func diaryScroll(viewportHeight: CGFloat, playbackViewport: CGRect) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: D1Spacing.major) {
                    if demoLibrary != nil {
                        Text(language.text("Demo collection · Dates and stories are illustrative", "演示内容 · 日期与文字为展示编排"))
                            .font(.system(size: 12)).foregroundStyle(Color.d1TextTertiary)
                            .padding(.top, 4).accessibilityIdentifier("demo.collection.notice")
                    }
                    if let importStatus {
                        LifeImportStatusBanner(status: importStatus, onOpenDetails: onImportDetails)
                    }
                    if store.selectedDayIsLoading {
                        Text(language.text("Opening this day…", "正在读取这一天…"))
                            .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                    }
                    if let failedID = store.selectedDayFailedID {
                        HStack {
                            Text(language.text("Couldn’t load this day.", "暂时无法读取这一天。"))
                                .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                            Spacer()
                            Button(language.text("Try again", "重试")) { Task { await store.selectDay(failedID) } }
                                .font(.d1CompactAction).frame(minHeight: 44).buttonStyle(.plain)
                        }.accessibilityIdentifier("life.day.failed")
                    }
                    if store.isInitialLoading {
                        Text(language.text("Loading memories…", "正在读取记忆…"))
                            .font(.d1Body).foregroundStyle(Color.d1TextSecondary)
                    } else if let error = store.initialErrorMessage, store.today == nil {
                        initialFailure(error)
                    } else {
                        ForEach(Array(store.visibleDays.enumerated()), id: \.element.id) { index, day in
                            DiaryDaySection(day: day, showsDivider: index > 0,
                                            showsLocalImportStatus: importStatus != nil,
                                            playbackViewport: playbackViewport,
                                            pageActive: homeVisible && !calendarOverlayVisible && mediaSelection == nil,
                                            onBackToLatest: { Task { await store.selectDay(store.todayID) } },
                                            onRecap: { recap, source in
                                                mediaSelection = .init(media: recap.media, title: language.text("Daily recap", "每日回顾"), source: source, isRecap: true, hasAudio: recap.hasAudio)
                                            })
                                .id(dayAnchor(day.id))
                                .background {
                                    GeometryReader { geometry in
                                        Color.clear.preference(key: DiarySectionPositionPreference.self,
                                            value: [day.id: geometry.frame(in: .named("diary.viewport")).minY])
                                    }
                                }
                        }
                        historyFooter
                    }
                    Color.clear.frame(height: 20)
                }
                .padding(.horizontal, D1Spacing.screen)
                .padding(.bottom, D1Spacing.section)
                .background {
                    GeometryReader { geometry in
                        // Include all content and its bottom padding; a tail
                        // marker alone cannot distinguish a short feed from
                        // reaching the bottom of a genuinely scrollable feed.
                        Color.clear.preference(key: DiaryContentBoundsPreference.self,
                            value: geometry.frame(in: .named("diary.viewport")))
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(calendarOverlayVisible)
            // Local archive updates already refresh on data revision and scene
            // activation. Do not inject an unlabelled UIKit pull-refresh spinner
            // into this fixed-header layout; transfer state belongs to the banner.
            .onChange(of: store.scrollRequestToken) { _, _ in
                guard let target = store.scrollTargetID else { return }
                readingDayID = target
                withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.7, 0.2, 1, duration: 0.28)) {
                    proxy.scrollTo(dayAnchor(target), anchor: .top)
                }
            }
        }
    }

    private var fixedHeader: some View {
        VStack(spacing: 0) {
            Button(action: openCalendar) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let labels = DiaryReadingPosition.labels(for: readingID, locale: locale) {
                            Text(labels.date)
                                .font(.system(size: readingDateSize, weight: .semibold)).tracking(-0.6)
                                .accessibilityIdentifier("diary.reading.date")
                            Text(labels.detail).font(.system(size: 12)).foregroundStyle(Color.d1TextSecondary)
                        } else {
                            Text("Life").font(.system(size: readingDateSize, weight: .medium))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 4) {
                        MemoryCalendarMiniature(model: miniatureModel, knownEmptyDayIDs: knownEmptyDayIDs)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .regular)).foregroundStyle(Color.d1TextTertiary)
                    }
                        .background {
                            GeometryReader { geometry in
                                Color.clear.preference(key: DiaryCalendarSourcePreference.self,
                                    value: geometry.frame(in: .named("diary.viewport")))
                            }
                        }
                }
                .frame(minHeight: 76)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("\(miniatureModel.monthLabel) memory calendar"))
            .accessibilityValue(Text(readingID))
            .accessibilityHint("Double tap to expand")
            .accessibilityIdentifier("diary.calendar.open")
            .accessibilityFocused($calendarEntryFocused)
        }
        .padding(.horizontal, D1Spacing.screen)
        .padding(.top, 4).padding(.bottom, 8)
        .background(Color.d1BackgroundBase)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.d1BorderSubtle.opacity(0.55)).frame(height: 0.5)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: DiaryHeaderHeightPreference.self, value: geometry.size.height)
            }
        }
    }

    private func calendarOverlay(in size: CGSize) -> some View {
        let source = calendarSource.isEmpty
            ? CGRect(x: max(16, size.width - 88), y: 44, width: 68, height: 53) : calendarSource
        let targetY = max(8, min(source.maxY + 8, max(8, size.height - 370)))
        let target = CGRect(x: 16, y: targetY, width: max(0, size.width - 32),
                            height: min(calendarHeight, max(80, size.height - targetY - 16)))
        let shell = calendarShellExpanded || reduceMotion ? target : source
        return ZStack(alignment: .topLeading) {
            Color.black.opacity(calendarShellExpanded ? 0.15 : 0)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { store.isCalendarExpanded = false }
                .accessibilityHidden(true)
            RoundedRectangle(cornerRadius: calendarShellExpanded ? 20 : 8)
                .fill(Color.d1BackgroundElevated)
                .shadow(color: .black.opacity(0.08), radius: 16, y: 4)
                .frame(width: shell.width, height: shell.height)
                .offset(x: shell.minX, y: shell.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            ScrollView {
                MemoryCalendar(model: expandedModel, isExpanded: true,
                               canMoveToNextMonth: store.canMoveToNextMonth,
                               onToggle: { store.isCalendarExpanded = false },
                               onPreviousMonth: { store.moveMonth(by: -1) },
                               onNextMonth: { store.moveMonth(by: 1) },
                               onSelectDay: { id in Task { await store.selectDay(id) } },
                               knownEmptyDayIDs: knownEmptyDayIDs,
                               isInteractive: calendarContentsVisible)
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: DiaryCalendarHeightPreference.self, value: geometry.size.height)
                        }
                    }
            }
            .scrollIndicators(.hidden)
            .frame(width: target.width, height: target.height)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .offset(x: target.minX, y: target.minY)
            .opacity(calendarContentsVisible ? 1 : 0)
            .allowsHitTesting(calendarContentsVisible)
            .accessibilityHidden(!calendarContentsVisible)
        }
    }

    private func openCalendar() {
        // Move the expanded month to the date being read without changing the
        // repository's day selection or manufacturing a new day.
        if let date = DiaryReadingPosition.date(for: readingID) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0)!
            let components = calendar.dateComponents([.year, .month], from: date)
            var localCalendar = Calendar(identifier: .gregorian)
            localCalendar.timeZone = .current
            if let monthStart = localCalendar.date(from: components) { store.visibleMonthStart = monthStart }
        }
        store.isCalendarExpanded = true
    }

    @MainActor private func animateCalendar(isOpening: Bool) async {
        let ease: (Double) -> Animation = { .timingCurve(0.2, 0.7, 0.2, 1, duration: $0) }
        do {
            if isOpening {
                if !calendarOverlayVisible {
                    calendarShellExpanded = false
                    calendarContentsVisible = false
                    calendarOverlayVisible = true
                }
                await Task.yield()
                try Task.checkCancellation()
                withAnimation(ease(reduceMotion ? 0.1 : 0.24)) { calendarShellExpanded = true }
                if !reduceMotion { try await Task.sleep(for: .milliseconds(240)) }
                try Task.checkCancellation()
                withAnimation(ease(reduceMotion ? 0.1 : 0.09)) { calendarContentsVisible = true }
            } else if calendarOverlayVisible {
                withAnimation(ease(reduceMotion ? 0.1 : 0.09)) { calendarContentsVisible = false }
                try await Task.sleep(for: .milliseconds(reduceMotion ? 100 : 90))
                try Task.checkCancellation()
                withAnimation(ease(reduceMotion ? 0.1 : 0.22)) { calendarShellExpanded = false }
                if !reduceMotion { try await Task.sleep(for: .milliseconds(220)) }
                try Task.checkCancellation()
                calendarOverlayVisible = false
                calendarEntryFocused = true
            }
        } catch { /* A reversed transition owns its new lifecycle. */ }
    }

    private func resetCalendar() {
        store.isCalendarExpanded = false
        calendarOverlayVisible = false
        calendarShellExpanded = false
        calendarContentsVisible = false
    }

    private func updateReadingPosition(viewportHeight: CGFloat) {
        guard !calendarOverlayVisible, !store.isInitialLoading else { return }
        readingDayID = DiaryReadingPosition.activeDay(orderedIDs: store.visibleDays.map(\.id),
            sectionMinY: sectionPositions, readingLine: DiaryReadingPosition.readingLine(headerHeight: headerHeight),
            contentBottom: contentBounds?.maxY, contentHeight: contentBounds?.height,
            viewportHeight: viewportHeight, fallback: readingDayID ?? store.todayID)
    }

    @ViewBuilder
    private var historyFooter: some View {
        switch store.historyLoadState {
        case .loading:
            Text("Loading earlier memories…")
                .font(.d1Caption)
                .foregroundStyle(Color.d1TextSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, D1Spacing.section)
        case .failed:
            VStack(spacing: D1Spacing.compact) {
                Text("Couldn’t load earlier memories.")
                    .font(.d1Caption)
                    .foregroundStyle(Color.d1TextSecondary)
                Button("Try Again") {
                    Task { await store.retryHistory() }
                }
                .font(.d1Action)
                .foregroundStyle(Color.d1TextPrimary)
                .d1MinimumTouchTarget()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, D1Spacing.section)
        case .idle:
            if store.canLoadMoreHistory {
                Color.clear
                    .frame(height: 1)
                    .onAppear {
                        Task { await store.loadNextHistoryPage() }
                    }
            }
        case .exhausted:
            EmptyView()
        }
    }

    private func initialFailure(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: D1Spacing.compact) {
            Text(language.text("Couldn’t open Life.", "暂时无法打开 Life。"))
                .font(.d1BodyEmphasis)
            Text(error)
                .font(.d1Caption)
                .foregroundStyle(Color.d1TextSecondary)
            Button("Try Again") {
                Task { await store.refresh() }
            }
            .font(.d1Action)
            .d1MinimumTouchTarget()
        }
    }

    private func dayAnchor(_ id: String) -> String {
        "diary-day-\(id)"
    }
}

private struct DiaryDaySection: View {
    let day: DiaryDayVM
    var showsDivider = false
    var showsLocalImportStatus = false
    var playbackViewport: CGRect = .zero
    var pageActive = false
    var onBackToLatest: () -> Void = {}
    var onRecap: (DailyRecapVM, CGRect) -> Void = { _, _ in }
    @Environment(\.locale) private var locale
    private var language: D1AppLanguage { locale.language.languageCode?.identifier == "zh" ? .simplifiedChinese : .english }
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if showsDivider {
                HStack(spacing: 12) {
                    Text(DiaryReadingPosition.labels(for: day.id, locale: locale)?.date ?? day.dateLabel)
                        .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                    Rectangle().fill(Color.d1BorderSubtle).frame(height: 0.5)
                }.padding(.vertical, 4)
            }
            statusContent
            DemoEditorialTimeline(day: day, playbackViewport: playbackViewport, pageActive: pageActive, onRecap: onRecap)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("diary.day." + day.id)
    }

    @ViewBuilder
    private var statusContent: some View {
        switch day.presentationState {
        case .ready:
            EmptyView()
        case .unsynced, .readyWithNewRecordings:
            if !showsLocalImportStatus { NewRecordingsCard() }
        case .preparing:
            if !showsLocalImportStatus {
                statusText("Preparing your memories...", "正在整理记忆…")
            }
        case .readyWhilePreparing:
            if !showsLocalImportStatus {
                statusText("Preparing new memories...", "正在整理新的记忆…")
            }
        case .zeroCurated:
            statusText("No memories were created from today's recordings.", "今天的素材没有形成记忆。")
        case .noRecordings:
            statusText("No memories yet today.", "今天还没有生成记忆。")
        case .emptyPastDay:
            VStack(alignment: .leading, spacing: 8) {
                statusText("No memories for this day.", "这一天暂无记忆。")
                Button(language.text("Back to latest", "回到最近"), action: onBackToLatest)
                    .font(.d1CompactAction).foregroundStyle(Color.d1TextSecondary)
                    .frame(minHeight: 44).buttonStyle(.plain).accessibilityIdentifier("life.backToLatest")
            }.padding(.vertical, 24)
        }
    }

    private func statusText(_ english: String, _ chinese: String) -> some View {
        Text(language.text(english, chinese))
            .font(.d1Body)
            .foregroundStyle(Color.d1TextSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NewRecordingsCard: View {
    var body: some View {
        HStack(spacing: D1Spacing.compact) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Color.d1AccentFill)
                .frame(width: 4, height: 40)

            VStack(alignment: .leading, spacing: D1Spacing.micro) {
                Text("New recordings on Nexleap One")
                    .font(.d1CaptionEmphasis)
                    .foregroundStyle(Color.d1TextPrimary)
                Text("Sync when you're ready")
                    .font(.d1Caption)
                    .foregroundStyle(Color.d1TextSecondary)
            }
            Spacer()
        }
        .padding(.horizontal, D1Spacing.content)
        .frame(minHeight: 64)
        .background(Color.d1BackgroundElevated)
        .clipShape(RoundedRectangle(cornerRadius: D1Radius.media, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
