import Foundation

enum DiaryOneStorageLocation {
    static func baseURL(storageNamespace: String) -> URL {
        precondition(
            !storageNamespace.isEmpty && !storageNamespace.contains("/"),
            "The app storage namespace must be one path component."
        )
        if ProcessInfo.processInfo.arguments.contains("-ui-testing") {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "DiaryOneUITest-\(ProcessInfo.processInfo.processIdentifier)",
                    isDirectory: true
                )
        }
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        return applicationSupport.appendingPathComponent(storageNamespace, isDirectory: true)
    }
}

enum DiaryTodayStateResolver {
    static func resolve(
        hasAcceptedResult: Bool,
        curatedItemCount: Int,
        rawAssetIDs: Set<UUID>,
        coveredAssetIDs: Set<UUID>,
        isPreparing: Bool
    ) -> DiaryDayPresentationState {
        let hasNewRecordings = !rawAssetIDs.subtracting(coveredAssetIDs).isEmpty
        if hasAcceptedResult, curatedItemCount > 0 {
            if isPreparing { return .readyWhilePreparing }
            if hasNewRecordings { return .readyWithNewRecordings }
            return .ready
        }
        if isPreparing { return .preparing }
        if hasAcceptedResult {
            return hasNewRecordings ? .unsynced : .zeroCurated
        }
        return rawAssetIDs.isEmpty ? .noRecordings : .unsynced
    }
}

actor ArchiveDiaryRepository: DiaryRepository {
    private let rawAssetStore: FileRawAssetStore
    private let diaryArchive: FileDiaryArchive
    private let fixedNow: Date?
    private let timeZone: TimeZone

    init(
        rawAssetStore: FileRawAssetStore,
        diaryArchive: FileDiaryArchive,
        fixedNow: Date? = nil,
        timeZone: TimeZone = .current
    ) {
        self.rawAssetStore = rawAssetStore
        self.diaryArchive = diaryArchive
        self.fixedNow = fixedNow
        self.timeZone = timeZone
    }

    func overview() async throws -> DiaryOverviewVM {
        let (raw, archive) = try await snapshots()
        let today = LocalDay(date: fixedNow ?? Date(), timeZone: timeZone)
        let latestResults = DiaryResultSelection.latestByDay(archive.results)
        let result = latestResults[today]
        let todayAssets = raw.assets.filter { $0.localDay == today }
        let isPreparing = archive.runs.contains { $0.day == today && Self.isActive($0.phase) }
        let state = DiaryTodayStateResolver.resolve(
            hasAcceptedResult: result != nil,
            curatedItemCount: (result?.chapters.count ?? 0) + (result?.ahas.count ?? 0),
            rawAssetIDs: Set(todayAssets.map(\.id)),
            coveredAssetIDs: result.map(Self.coveredAssetIDs) ?? [],
            isPreparing: isPreparing
        )
        let todayViewModel = try await makeDay(
            day: today,
            result: result,
            rawAssets: raw.assets,
            presentationState: state,
            isToday: true
        )

        var activities: [String: DiaryCalendarActivityVM] = [:]
        for (day, accepted) in latestResults where Self.hasCuratedContent(accepted) {
            activities[day.rawValue] = .memory
        }
        for run in archive.runs where Self.isActive(run.phase) {
            activities[run.day.rawValue] = .preparing
        }
        return DiaryOverviewVM(
            todayID: today.rawValue,
            today: todayViewModel,
            calendarActivities: activities
        )
    }

    func history(before cursor: String?, limit: Int) async throws -> DiaryHistoryPageVM {
        guard limit > 0 else { return DiaryHistoryPageVM(days: [], nextCursor: nil) }
        let (raw, archive) = try await snapshots()
        let today = LocalDay(date: fixedNow ?? Date(), timeZone: timeZone)
        let candidates = DiaryResultSelection.latestByDay(archive.results)
            .filter { day, result in
                day < today
                    && Self.hasCuratedContent(result)
                    && (cursor.map { day.rawValue < $0 } ?? true)
            }
            .sorted { $0.key > $1.key }
        let selected = Array(candidates.prefix(limit))
        var days: [DiaryDayVM] = []
        days.reserveCapacity(selected.count)
        for (day, result) in selected {
            days.append(try await makeDay(
                day: day,
                result: result,
                rawAssets: raw.assets,
                presentationState: .ready,
                isToday: false
            ))
        }
        return DiaryHistoryPageVM(
            days: days,
            nextCursor: candidates.count > selected.count ? selected.last?.key.rawValue : nil
        )
    }

    func day(id: String) async throws -> DiaryDayVM? {
        let target = LocalDay(rawValue: id)
        let (raw, archive) = try await snapshots()
        guard let result = DiaryResultSelection.latestByDay(archive.results)[target] else { return nil }
        let today = LocalDay(date: fixedNow ?? Date(), timeZone: timeZone)
        return try await makeDay(
            day: target,
            result: result,
            rawAssets: raw.assets,
            presentationState: Self.hasCuratedContent(result) ? .ready : .emptyPastDay,
            isToday: target == today
        )
    }

    private func snapshots() async throws -> (RawAssetLedgerSnapshot, DiaryArchiveSnapshot) {
        async let rawSnapshot = rawAssetStore.snapshot()
        async let archiveSnapshot = diaryArchive.snapshot()
        return try await (rawSnapshot, archiveSnapshot)
    }

    private func makeDay(
        day: LocalDay,
        result: DiaryDayResult?,
        rawAssets: [RawAsset],
        presentationState: DiaryDayPresentationState,
        isToday: Bool
    ) async throws -> DiaryDayVM {
        let items: [DiaryFeedItemVM]
        if let result {
            items = try await makeItems(result: result, rawAssets: rawAssets)
        } else {
            items = []
        }
        return DiaryDayVM(
            id: day.rawValue,
            heading: heading(for: day, isToday: isToday),
            dateLabel: dateLabel(for: day),
            canShare: isToday && !items.isEmpty,
            presentationState: presentationState,
            items: items
        )
    }

    private func makeItems(
        result: DiaryDayResult,
        rawAssets: [RawAsset]
    ) async throws -> [DiaryFeedItemVM] {
        let momentsByID = Dictionary(uniqueKeysWithValues: result.moments.map { ($0.id, $0) })
        let rawByID = Dictionary(uniqueKeysWithValues: rawAssets.map { ($0.id, $0) })
        var timed: [(Date, String, DiaryFeedItemVM)] = []

        for chapter in result.chapters {
            let heroMoment = momentsByID[chapter.heroMomentID]
            let heroAssetID = chapter.heroAssetID ?? heroMoment?.rawAssetID
            var heroMedia: DiaryMediaVM?
            if let heroAssetID,
               let rawAsset = rawByID[heroAssetID],
               let url = try? await rawAssetStore.mediaURL(for: rawAsset) {
                heroMedia = DiaryMediaVM(
                    url: url,
                    kind: rawAsset.kind == .video ? .video : .photo
                )
            }
            let viewModel = ChapterSummaryVM(
                id: "\(result.id):\(chapter.id)",
                timeLabel: chapter.timeLabel.isEmpty ? nil : chapter.timeLabel,
                title: chapter.title,
                tags: chapter.tagIDs.map(Self.displayTag),
                story: chapter.story,
                heroMedia: heroMedia,
                reference: MemoryReference(
                    dayID: result.day.rawValue, resultID: result.id,
                    revisionID: result.revisionID, chapterID: chapter.id
                )
            )
            timed.append((heroMoment?.capturedAt ?? result.acceptedAt, chapter.id, .chapter(viewModel)))
        }

        for aha in result.ahas {
            let heroMoment = momentsByID[aha.heroMomentID]
            let viewModel = SmallMemoryVM(
                id: "\(result.id):\(aha.id)",
                text: aha.momentLine
            )
            timed.append((heroMoment?.capturedAt ?? result.acceptedAt, aha.id, .smallMemory(viewModel)))
        }
        return timed.sorted {
            if $0.0 != $1.0 { return $0.0 < $1.0 }
            return $0.1 < $1.1
        }.map(\.2)
    }

    private func heading(for day: LocalDay, isToday: Bool) -> String {
        if isToday { return "Today" }
        guard let date = day.date(in: timeZone) else { return "Day" }
        let today = LocalDay(date: fixedNow ?? Date(), timeZone: timeZone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if let todayDate = today.date(in: timeZone),
           let yesterday = calendar.date(
            byAdding: .day,
            value: -1,
            to: todayDate
           ),
           LocalDay(date: yesterday, timeZone: timeZone) == day {
            return "Yesterday"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }

    private func dateLabel(for day: LocalDay) -> String {
        guard let date = day.date(in: timeZone) else { return day.rawValue }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    private static func hasCuratedContent(_ result: DiaryDayResult) -> Bool {
        !result.chapters.isEmpty || !result.ahas.isEmpty
    }

    private static func isActive(_ phase: DayProcessingPhase) -> Bool {
        switch phase {
        case .preparingEvidence, .uploading, .queued, .processing, .delayed:
            true
        case .idle, .ready, .failed:
            false
        }
    }

    private static func coveredAssetIDs(_ result: DiaryDayResult) -> Set<UUID> {
        var covered = Set(result.moments.map(\.rawAssetID))
        for moment in result.moments { covered.formUnion(moment.rawAssetIDs ?? []) }
        covered.formUnion(result.researchObservations?.map(\.rawAssetID) ?? [])
        covered.formUnion(result.stagedObservations?.map(\.rawAssetID) ?? [])
        for chapter in result.chapters {
            if let hero = chapter.heroAssetID { covered.insert(hero) }
            covered.formUnion(chapter.selectedMedia?.map(\.rawAssetID) ?? [])
        }
        for aha in result.ahas {
            if let hero = aha.heroAssetID { covered.insert(hero) }
            covered.formUnion(aha.selectedMedia?.map(\.rawAssetID) ?? [])
        }
        return covered
    }

    private static func displayTag(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .lowercased()
            .capitalized
    }
}

extension ProductDependencies {
    static func archiveBacked(storageNamespace: String) -> ProductDependencies {
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: storageNamespace)
        let raw = FileRawAssetStore(rootURL: base.appendingPathComponent("RawAssets", isDirectory: true))
        let archive = FileDiaryArchive(rootURL: base.appendingPathComponent("DiaryArchive", isDirectory: true))
        let notes = FileUserStoryStore(rootURL: base.appendingPathComponent("UserStories", isDirectory: true))
        return ProductDependencies(
            diaryRepository: ArchiveDiaryRepository(
                rawAssetStore: raw, diaryArchive: archive
            ),
            memoryRepository: Build2DeferredMemoryRepository(),
            accountRepository: Build1AccountRepository(),
            deviceGateway: Build1DeviceGateway(),
            localProfileStore: FileLocalProfileStore(rootURL: base.appendingPathComponent("LocalProfile", isDirectory: true)),
            detailRepository: ArchiveMemoryDetailRepository(rawAssetStore: raw, diaryArchive: archive),
            userStoryStore: notes,
            searchSource: ArchiveChapterSearchSource(archive: archive, userStories: notes),
            searchScopeID: storageNamespace
        )
    }
}

private struct Build2DeferredMemoryRepository: MemoryRepository {
    let calendar = MemoryCalendarVM(monthLabel: "", leadingBlankCount: 0, days: [])
    let diaryDays: [DiaryDayVM] = []
    let capturedByYou: [CapturedItemVM] = []
    let topics: [TopicVM] = []
}

extension DiaryOneProductUIConfiguration {
    static func archiveBacked(
        storageNamespace: String,
        dataRefreshToken: Int = 0,
        onProfileHold: (() -> Void)? = nil,
        onImportMedia: (() -> Void)? = nil,
        displayPreferences: LocalDisplayPreferencesStore? = nil,
        localImportStatus: LifeImportStatus? = nil
    ) -> DiaryOneProductUIConfiguration {
        DiaryOneProductUIConfiguration(
            dependencies: .archiveBacked(storageNamespace: storageNamespace),
            initialTab: .diary,
            onProfileHold: onProfileHold,
            dataRefreshToken: dataRefreshToken,
            onImportMedia: onImportMedia,
            displayPreferences: displayPreferences,
            localImportStatus: localImportStatus
        )
    }
}
