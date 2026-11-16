import Foundation

struct Build1MemoryRepository: MemoryRepository, Sendable {
    let calendar = MemoryCalendarVM(
        monthLabel: "August 2026",
        leadingBlankCount: 5,
        days: (1...31).map { day in
            MemoryCalendarDayVM(
                day: day,
                hasMemory: [1, 2, 3, 5, 6, 8, 9, 10, 12, 13, 14, 16].contains(day),
                isToday: day == 16
            )
        }
    )

    let diaryDays: [DiaryDayVM] = [
        DiaryDayVM(
            id: "2026-08-16",
            heading: "Today",
            dateLabel: "Aug 16",
            canShare: true,
            items: [
                .chapter(
                    ChapterSummaryVM(
                        id: "morning-fishing",
                        timeLabel: "Morning",
                        title: "Morning Fishing",
                        tags: ["Fishing", "Outdoors"],
                        story: "A quiet morning beside the lake."
                    )
                ),
                .smallMemory(
                    SmallMemoryVM(
                        id: "rainbow-pavement",
                        text: "A brief rainbow caught the wet pavement."
                    )
                ),
                .chapter(
                    ChapterSummaryVM(
                        id: "afternoon-citywalk",
                        timeLabel: "Afternoon",
                        title: "Afternoon Citywalk",
                        tags: ["Citywalk", "Dog walk"],
                        story: "The city slowed down for a walk with no destination."
                    )
                )
            ]
        ),
        DiaryDayVM(
            id: "2026-08-15",
            heading: "Yesterday",
            dateLabel: "Aug 15",
            canShare: false,
            items: [
                .chapter(
                    ChapterSummaryVM(
                        id: "dinner-with-friends",
                        timeLabel: "Evening",
                        title: "Dinner with Friends",
                        tags: ["Friends", "Dinner"],
                        story: "Dinner ran long, and nobody seemed in a hurry to leave."
                    )
                )
            ]
        ),
        DiaryDayVM(
            id: "2026-08-14",
            heading: "Thursday",
            dateLabel: "Aug 14",
            canShare: false,
            items: [
                .chapter(
                    ChapterSummaryVM(
                        id: "slow-studio-morning",
                        timeLabel: "Morning",
                        title: "A Slow Studio Morning",
                        tags: ["Studio", "Coffee"],
                        story: "Coffee, sketches, and an unhurried start to the day."
                    )
                )
            ]
        )
    ]

    let capturedByYou: [CapturedItemVM] = (1...4).map { index in
        CapturedItemVM(
            id: "manual-capture-\(index)",
            source: .manualCapture,
            mediaKind: .photo,
            accessibilityLabel: "Captured photo \(index)"
        )
    }

    let topics: [TopicVM] = [
        TopicVM(id: "fishing", title: "Fishing"),
        TopicVM(id: "running", title: "Running"),
        TopicVM(id: "model-building", title: "Model Building"),
        TopicVM(id: "coffee", title: "Coffee"),
        TopicVM(id: "architecture", title: "Architecture"),
        TopicVM(id: "city-walk", title: "City Walk")
    ]
}

struct Build1DiaryRepository: DiaryRepository {
    private let source = Build1MemoryRepository()

    func overview() async throws -> DiaryOverviewVM {
        let activityPairs: [(String, DiaryCalendarActivityVM)] = source.calendar.days.compactMap { day in
            guard day.hasMemory else { return nil }
            return (String(format: "2026-08-%02d", day.day), DiaryCalendarActivityVM.memory)
        }
        let activities = Dictionary(uniqueKeysWithValues: activityPairs)
        return DiaryOverviewVM(
            todayID: "2026-08-16",
            today: source.diaryDays[0],
            calendarActivities: activities
        )
    }

    func history(before cursor: String?, limit: Int) async throws -> DiaryHistoryPageVM {
        let candidates = source.diaryDays.dropFirst().filter { day in
            cursor.map { day.id < $0 } ?? true
        }
        let page = Array(candidates.prefix(max(0, limit)))
        let hasMore = candidates.count > page.count
        return DiaryHistoryPageVM(
            days: page,
            nextCursor: hasMore ? page.last?.id : nil
        )
    }

    func day(id: String) async throws -> DiaryDayVM? {
        source.diaryDays.first { $0.id == id }
    }
}

struct Build1AccountRepository: AccountRepository {
    let profile = AccountProfileVM(
        displayName: "Gordon",
        email: "gordon@example.com",
        avatarInitial: "G",
        whatMatters: [],
        currentPlanLabel: "Basic",
        languageLabel: "English",
        appVersion: "1.0.0"
    )
}

struct Build1DeviceGateway: DeviceGateway {
    let status = DeviceStatusVM(
        connection: .disconnected,
        connectionLabel: "Not connected",
        availabilityLabel: "Unavailable",
        rows: [
            DeviceStatusRowVM(id: "storage", label: "Storage", value: "Unavailable"),
            DeviceStatusRowVM(id: "new-recordings", label: "New recordings", value: "Unavailable"),
            DeviceStatusRowVM(id: "ready-to-sync", label: "Ready to sync", value: "Unavailable"),
            DeviceStatusRowVM(id: "last-synced", label: "Last synced", value: "Unavailable")
        ],
        canSync: false,
        canOpenAutomaticCapture: false,
        canOpenSettings: false
    )
}

extension ProductDependencies {
    static var build1: ProductDependencies {
        ProductDependencies(
            diaryRepository: Build1DiaryRepository(),
            memoryRepository: Build1MemoryRepository(),
            accountRepository: Build1AccountRepository(),
            deviceGateway: Build1DeviceGateway()
        )
    }
}
