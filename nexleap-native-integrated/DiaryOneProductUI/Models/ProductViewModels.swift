import Foundation

enum ProductTab: String, CaseIterable, Identifiable, Hashable, Sendable {
    case diary = "Diary"
    case memory = "Memory"
    case device = "Device"
    case account = "Account"

    var id: String { rawValue }

    // Keep persisted routing and accessibility identifiers stable; names are UI copy.
    var displayTitle: String { self == .diary ? "Life" : rawValue }

    var systemSymbol: String? {
        switch self {
        case .diary: "square.grid.2x2"
        case .memory: "square.stack"
        case .device: "link"
        case .account: nil // Preserve the approved Account glyph.
        }
    }
}

struct MemoryCalendarDayVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let day: Int
    let hasMemory: Bool
    let isToday: Bool
    let isPreparing: Bool
    let isSelected: Bool
    let isFuture: Bool

    init(
        id: String? = nil,
        day: Int,
        hasMemory: Bool,
        isToday: Bool,
        isPreparing: Bool = false,
        isSelected: Bool = false,
        isFuture: Bool = false
    ) {
        self.id = id ?? String(day)
        self.day = day
        self.hasMemory = hasMemory
        self.isToday = isToday
        self.isPreparing = isPreparing
        self.isSelected = isSelected
        self.isFuture = isFuture
    }
}

struct MemoryCalendarVM: Equatable, Hashable, Sendable {
    let monthLabel: String
    let leadingBlankCount: Int
    let days: [MemoryCalendarDayVM]
}

enum DiaryMediaKindVM: String, Equatable, Hashable, Sendable {
    case photo
    case video
}

struct DiaryMediaVM: Equatable, Hashable, Sendable {
    let url: URL
    let kind: DiaryMediaKindVM
    var focusTimeMS: Int? = nil
}

struct ChapterSummaryVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let reference: MemoryReference?
    let timeLabel: String?
    let title: String
    let tags: [String]
    let story: String
    let heroMedia: DiaryMediaVM?
    let locationLabel: String?
    let previewText: String?
    let heroLoopURL: URL?

    init(
        id: String,
        timeLabel: String?,
        title: String,
        tags: [String],
        story: String,
        heroMedia: DiaryMediaVM? = nil,
        reference: MemoryReference? = nil,
        locationLabel: String? = nil,
        previewText: String? = nil,
        heroLoopURL: URL? = nil
    ) {
        self.id = id
        self.reference = reference
        self.timeLabel = timeLabel
        self.title = title
        self.tags = tags
        self.story = story
        self.heroMedia = heroMedia
        self.locationLabel = locationLabel
        self.previewText = previewText
        self.heroLoopURL = heroLoopURL
    }
}

struct SmallMemoryVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let text: String
    var media: DiaryMediaVM? = nil
    var timeLabel: String? = nil
}

enum DiaryFeedItemVM: Identifiable, Equatable, Hashable, Sendable {
    case chapter(ChapterSummaryVM)
    case smallMemory(SmallMemoryVM)

    var id: String {
        switch self {
        case let .chapter(chapter):
            return "chapter-\(chapter.id)"
        case let .smallMemory(memory):
            return "small-memory-\(memory.id)"
        }
    }
}

enum DiaryDayPresentationState: String, Equatable, Hashable, Sendable {
    case ready
    case unsynced
    case preparing
    case readyWithNewRecordings
    case readyWhilePreparing
    case zeroCurated
    case noRecordings
    case emptyPastDay
}

struct DiaryDayVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let heading: String
    let dateLabel: String
    let canShare: Bool
    let presentationState: DiaryDayPresentationState
    let items: [DiaryFeedItemVM]
    var isDemo = false
    var recap: DailyRecapVM? = nil

    init(
        id: String,
        heading: String,
        dateLabel: String,
        canShare: Bool,
        presentationState: DiaryDayPresentationState = .ready,
        items: [DiaryFeedItemVM]
    ) {
        self.id = id
        self.heading = heading
        self.dateLabel = dateLabel
        self.canShare = canShare
        self.presentationState = presentationState
        self.items = items
    }

    var shareText: String {
        let chapterLines = items.compactMap { item -> String? in
            guard case let .chapter(chapter) = item else { return nil }
            return "\(chapter.title)\n\(chapter.story)"
        }
        return ([heading, dateLabel] + chapterLines).joined(separator: "\n\n")
    }
}

/// Already-published resource; the UI never generates a recap by counting chapters.
struct DailyRecapVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let media: DiaryMediaVM
    let poster: DiaryMediaVM?
    let durationSeconds: Double
    let chapterCount: Int
    let hasAudio: Bool
}

enum DiaryCalendarActivityVM: String, Equatable, Hashable, Sendable {
    case memory
    case preparing
}

struct DiaryOverviewVM: Equatable, Sendable {
    let todayID: String
    let today: DiaryDayVM
    let calendarActivities: [String: DiaryCalendarActivityVM]
}

struct DiaryHistoryPageVM: Equatable, Sendable {
    let days: [DiaryDayVM]
    let nextCursor: String?
}

struct MomentVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let timeLabel: String
    let caption: String
}

struct ChapterDetailVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let dateLabel: String
    let timeLabel: String?
    let tags: [String]
    let aiStory: String
    let moments: [MomentVM]
    let userStory: String?
}

struct SearchResultVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let dateLabel: String
    let excerpt: String
}

enum CapturedItemSource: String, Equatable, Hashable, Sendable {
    case manualCapture
    case deviceCapture
    case photoLibraryTest
}

struct CapturedItemVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let source: CapturedItemSource
    let mediaKind: CapturedMediaKind
    let accessibilityLabel: String
    var media: DiaryMediaVM? = nil
    /// Explicit still from the same media. Never substitutes for the playable file.
    var poster: DiaryMediaVM? = nil
}

enum CapturedMediaKind: Equatable, Hashable, Sendable {
    case photo
    case video
}

struct CapturedByYouSummary: Equatable, Sendable {
    let items: [CapturedItemVM]

    init(items: [CapturedItemVM]) {
        // Internal album tests and unspecified device captures are not Manual Originals.
        self.items = items.filter { $0.source == .manualCapture }
    }

    var photoCount: Int { items.filter { $0.mediaKind == .photo }.count }
    var videoCount: Int { items.filter { $0.mediaKind == .video }.count }

    var countLabel: String {
        "\(photoCount) \(photoCount == 1 ? "photo" : "photos") · \(videoCount) \(videoCount == 1 ? "video" : "videos")"
    }
}

struct TopicVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
}

struct MemoryPreferenceVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let statement: String
}

struct AccountProfileVM: Equatable, Hashable, Sendable {
    let displayName: String
    let email: String
    let avatarInitial: String
    let whatMatters: [MemoryPreferenceVM]
    let currentPlanLabel: String
    let languageLabel: String
    let appVersion: String
}

enum DeviceConnectionState: Equatable, Hashable, Sendable {
    case disconnected
}

struct DeviceStatusRowVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let label: String
    let value: String
}

struct DeviceStatusVM: Equatable, Hashable, Sendable {
    let connection: DeviceConnectionState
    let connectionLabel: String
    let availabilityLabel: String
    let rows: [DeviceStatusRowVM]
    let canSync: Bool
    let canOpenAutomaticCapture: Bool
    let canOpenSettings: Bool
}

protocol MemoryRepository {
    var calendar: MemoryCalendarVM { get }
    var diaryDays: [DiaryDayVM] { get }
    var capturedByYou: [CapturedItemVM] { get }
    var topics: [TopicVM] { get }
    var lifestyleSeries: [LifestyleSeriesVM] { get }
}

extension MemoryRepository {
    // Existing topic/tag repositories cannot silently manufacture lifestyle evidence.
    var lifestyleSeries: [LifestyleSeriesVM] { [] }
}

protocol DiaryRepository: Sendable {
    func overview() async throws -> DiaryOverviewVM
    func history(before cursor: String?, limit: Int) async throws -> DiaryHistoryPageVM
    func day(id: String) async throws -> DiaryDayVM?
}

protocol AccountRepository {
    var profile: AccountProfileVM { get }
}

protocol DeviceGateway {
    var status: DeviceStatusVM { get }
}

struct ProductDependencies {
    let diaryRepository: any DiaryRepository
    let memoryRepository: any MemoryRepository
    let accountRepository: any AccountRepository
    let localProfileStore: any LocalProfileStore
    let deviceGateway: any DeviceGateway
    let detailRepository: any MemoryDetailRepository
    let userStoryStore: any UserStoryStore
    let searchSource: any ChapterSearchSource
    let searchService: any ChapterSearchService
    /// Stable for refreshes of the same storage namespace; changes reset UI state.
    let searchScopeID: String

    init(
        diaryRepository: any DiaryRepository,
        memoryRepository: any MemoryRepository,
        accountRepository: any AccountRepository,
        deviceGateway: any DeviceGateway,
        localProfileStore: any LocalProfileStore = PreviewLocalProfileStore(),
        detailRepository: any MemoryDetailRepository = UnavailableMemoryDetailRepository(),
        userStoryStore: any UserStoryStore = PreviewUserStoryStore(),
        searchSource: any ChapterSearchSource = UnavailableChapterSearchSource(),
        searchService: any ChapterSearchService = BasicChapterSearchService(),
        searchScopeID: String = UUID().uuidString
    ) {
        self.diaryRepository = diaryRepository
        self.memoryRepository = memoryRepository
        self.accountRepository = accountRepository
        self.localProfileStore = localProfileStore
        self.deviceGateway = deviceGateway
        self.detailRepository = detailRepository
        self.userStoryStore = userStoryStore
        self.searchSource = searchSource
        self.searchService = searchService
        self.searchScopeID = searchScopeID
    }
}
