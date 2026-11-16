import Foundation

/// Curated POV presentation fixtures. Never inserted into the real archive or sent
/// to a service. Staged dates, times and places are NOT capture metadata.
struct NexleapDemoCatalog: DiaryRepository, MemoryRepository, MemoryDetailRepository, Sendable {
    static let version = "demo1029-pov-061-v1"
    let root: URL
    private let pack: DemoPOVPack?
    init(root: URL) {
        self.root = root
        pack = (try? Data(contentsOf: root.appendingPathComponent("chapter-manifest.json")))
            .flatMap { try? JSONDecoder().decode(DemoPOVPack.self, from: $0) }
    }
    static var bundled: NexleapDemoCatalog? {
        Bundle.main.url(forResource: "NexleapDemoMedia1029", withExtension: "bundle")
            .map { NexleapDemoCatalog(root: $0) }
    }
    func file(_ name: String) -> URL { root.appendingPathComponent(name) }
    func poster(_ name: String) -> DiaryMediaVM { .init(url: file(name), kind: .photo) }
    static func reference(_ id: String, day: String) -> MemoryReference {
        .init(dayID: day, resultID: "demo1029-" + day, revisionID: version, chapterID: id)
    }
    struct Chapter: Sendable {
        let id: String, day: String, title: String, time: String, story: String, prefix: String
        let tags: [String]
        var location: String? = nil
        /// Fixture presentation dates may move without re-keying existing notes.
        var storageDay: String? = nil
        var generated = false
        var original = ""
        var reference: MemoryReference { NexleapDemoCatalog.reference(id, day: storageDay ?? day) }
    }
    var chapters: [Chapter] {
        (pack?.chapters ?? []).map { item in
            Chapter(id: item.id, day: item.demoPresentation?.day ?? "2026-08-16", title: item.title.en,
                    time: item.demoPresentation?.time ?? ["hiking": "09:20", "cycling": "13:40", "citywalk": "17:10"][item.id] ?? "",
                    story: item.summary.en, prefix: item.id, tags: item.tags.map(\.en),
                    location: item.demoPresentation?.place?.en,
                    storageDay: item.demoPresentation?.storageDay,
                    original: item.materials.first(where: { $0.type == "video" })?.src ?? "")
        }
    }
    private func source(_ chapter: Chapter) -> DemoPOVChapter? { pack?.chapters.first { $0.id == chapter.id } }
    /// The bundled manifest is also the web demo's copy source. New fixture
    /// captions must not require a second, easily outdated translation table.
    var translations: [String: String] {
        var result: [String: String] = [:]
        for chapter in pack?.chapters ?? [] {
            var texts = [chapter.title, chapter.summary] + chapter.tags + chapter.materials.map(\.caption)
            if let teaser = chapter.teaser { texts.append(teaser) }
            if let place = chapter.demoPresentation?.place { texts.append(place) }
            for text in texts { result[text.en] = text.zh }
        }
        return result
    }
    func summary(_ chapter: Chapter) -> ChapterSummaryVM {
        ChapterSummaryVM(id: chapter.id, timeLabel: chapter.time, title: chapter.title, tags: chapter.tags,
              story: chapter.story, heroMedia: hero(chapter), reference: chapter.reference, locationLabel: chapter.location,
              previewText: source(chapter)?.teaser?.en, heroLoopURL: source(chapter).map { file($0.hero.src) })
    }
    func hero(_ chapter: Chapter) -> DiaryMediaVM {
        poster(source(chapter)?.hero.poster ?? "")
    }
    var diaryDays: [DiaryDayVM] {
        guard !chapters.isEmpty else { return [] }
        let groups = Dictionary(grouping: chapters, by: \.day)
        return groups.keys.sorted(by: >).map { id in
            let members = (groups[id] ?? []).sorted { $0.time > $1.time }
            var day = DiaryDayVM(id: id, heading: Self.dateLabel(id, format: "EEEE"), dateLabel: Self.dateLabel(id, format: "MMM d"),
                                canShare: true, items: members.map { .chapter(summary($0)) })
            day.isDemo = true
            // A fixture recap must name its own day. Never reuse one day's recap
            // on every day or infer generation eligibility from chapter count.
            let recap = pack?.recaps?.first { $0.day == id }
            let path = recap?.src ?? (id == "2026-08-16" && groups.count == 1 ? "recap.mp4" : nil)
            if let path, FileManager.default.isReadableFile(atPath: file(path).path) {
                day.recap = .init(id: "demo1029-curated-recap-" + id, media: .init(url: file(path), kind: .video),
                                  poster: members.first.map(hero), durationSeconds: 30,
                                  chapterCount: members.count, hasAudio: recap?.hasAudio ?? false)
            }
            return day
        }
    }
    var calendar: MemoryCalendarVM { .init(monthLabel: "August 2026", leadingBlankCount: 6, days: []) }
    var topics: [TopicVM] { [] }
    struct Original: Decodable, Sendable {
        let id: String, group: String, file: String, poster: String, kind: String
        let duration: Double?
        /// Deliberate fixture role, not a claim about source hardware or EXIF.
        var captureOrigin = "manual-demo-fixture"
        var importSource = "bundled-reference-media"
    }
    var originals: [Original] {
        (pack?.chapters ?? []).flatMap { chapter in
            chapter.materials.filter { $0.type == "video" }.map {
                Original(id: $0.id, group: "demo1029", file: $0.src, poster: $0.poster,
                         kind: "video", duration: $0.duration)
            }
        }
    }
    var generatedPhotos: [DiaryMediaVM] {
        // Photos are extracted reference frames, never classified as manual capture.
        (pack?.chapters ?? []).flatMap { $0.materials.filter { $0.type == "photo" }.map { poster($0.src) } }
    }
    var capturedByYou: [CapturedItemVM] {
        originals.filter { $0.captureOrigin == "manual-demo-fixture" }.map { item in
            CapturedItemVM(id: item.id, source: .manualCapture, mediaKind: .video,
                           accessibilityLabel: "Demo manual recording", media: .init(url: file(item.file), kind: .video),
                           poster: poster(item.poster))
        }
    }
    var lifestyleSeries: [LifestyleSeriesVM] { [] }
    func overview() async throws -> DiaryOverviewVM {
        .init(todayID: diaryDays.first?.id ?? "2026-08-16", today: diaryDays.first ?? .init(id: "2026-08-16", heading: "Sunday", dateLabel: "Aug 16", canShare: false, presentationState: .noRecordings, items: []),
              calendarActivities: Dictionary(uniqueKeysWithValues: diaryDays.map { ($0.id, .memory) }))
    }
    func history(before cursor: String?, limit: Int) async throws -> DiaryHistoryPageVM {
        let eligible = diaryDays.dropFirst().filter { day in cursor.map { day.id < $0 } ?? true }
        let days = Array(eligible.prefix(max(1, limit)))
        return .init(days: days, nextCursor: eligible.count > days.count ? days.last?.id : nil)
    }
    private static func dateLabel(_ id: String, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: id) else { return id }
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
    func day(id: String) async throws -> DiaryDayVM? { diaryDays.first { $0.id == id } }
    func detail(for reference: MemoryReference) async throws -> MemoryDetailVM? {
        guard let chapter = chapters.first(where: { $0.reference == reference }), let item = source(chapter) else { return nil }
        return .init(reference: reference, title: chapter.title, dateLabel: chapter.day, timeLabel: chapter.time,
                     tags: chapter.tags, aiStory: chapter.story, heroMedia: hero(chapter),
                     media: item.materials.map { material in
                         .init(id: material.id, kind: material.type == "photo" ? .photo : .originalVideo,
                               url: file(material.src), captureLabel: material.caption.en,
                               capturedByYou: material.type == "video",
                               presentationKind: MemoryMediaPresentationKind(rawValue: material.type) ?? .unspecified,
                               posterURL: file(material.poster), durationSeconds: material.duration, hasAudio: material.hasAudio)
                     }, isDemo: true, heroLoopURL: file(item.hero.src))
    }
}

private struct DemoPOVPack: Decodable, Sendable { let chapters: [DemoPOVChapter]; let recaps: [DemoPOVRecap]? }
private struct DemoPOVRecap: Decodable, Sendable { let day: String; let src: String; let hasAudio: Bool }
private struct DemoPOVText: Decodable, Sendable { let en: String; let zh: String }
private struct DemoPOVPresentation: Decodable, Sendable { let day: String; let time: String; let place: DemoPOVText?; let storageDay: String? }
private struct DemoPOVChapter: Decodable, Sendable {
    let id: String
    let title: DemoPOVText
    let summary: DemoPOVText
    let teaser: DemoPOVText?
    let tags: [DemoPOVText]
    let hero: DemoPOVHero
    let materials: [DemoPOVMaterial]
    let demoPresentation: DemoPOVPresentation?
}
private struct DemoPOVHero: Decodable, Sendable { let src: String; let poster: String }
private struct DemoPOVMaterial: Decodable, Sendable {
    let id: String; let type: String; let src: String; let poster: String
    let caption: DemoPOVText; let duration: Double?; let hasAudio: Bool
}

struct DemoChapterSearchSource: ChapterSearchSource {
    let catalog: NexleapDemoCatalog
    let notes: any UserStoryStore
    func snapshot() async throws -> ChapterSearchSourceSnapshot {
        var documents: [ChapterSearchDocument] = []
        for chapter in catalog.chapters {
            let note = try await notes.load(for: chapter.reference)
            var texts = [ChapterSearchText(origin: .title, text: chapter.title),
                         ChapterSearchText(origin: .title, text: DemoCopy.chinese(chapter.title)),
                         ChapterSearchText(origin: .aiStory, text: chapter.story),
                         ChapterSearchText(origin: .aiStory, text: DemoCopy.chinese(chapter.story))]
            texts += chapter.tags.flatMap { [.init(origin: .tag, text: $0), .init(origin: .tag, text: DemoCopy.chinese($0))] }
            if let text = note.text { texts.append(.init(origin: .yourStory, text: text)) }
            documents.append(.init(reference: chapter.reference, pipelineVersion: NexleapDemoCatalog.version,
                                   recordedMode: .localInteractionPreview, savedStoryVersion: note.version, texts: texts))
        }
        return .init(documents: documents)
    }
}

enum DemoCopy {
    static func text(_ value: String, locale: Locale) -> String {
        locale.language.languageCode?.identifier == "zh" ? chinese(value) : value
    }
    private static let catalogueTranslations = NexleapDemoCatalog.bundled?.translations ?? [:]
    static func chinese(_ value: String) -> String { catalogueTranslations[value] ?? translations[value] ?? value }
    static let translations: [String: String] = [
        "Woodland trail": "林间步道",
        "Tree-lined road": "林荫公路",
        "Old town": "老城区",
        "The trail opens up": "走着走着，山谷就开阔了",
        "A narrow trail leads between the trees, then the view opens beyond the rocks. Leaves, a wooden bridge, and hills in the distance give this walk its changing rhythm. It is the kind of view that makes stopping for a moment feel like part of the walk.": "小路穿过树林，木桥藏在叶影里。再望向山脊，远处的山谷慢慢展开。一路有近处的细节，也有值得停下来多看一会儿的风景。",
        "From the wooded path to an open horizon.": "从林间小路，走到开阔的远方。",
        "Hiking": "徒步",
        "Outdoors": "户外",
        "A path between the trees": "沿着林间小路",
        "The little wooden bridge": "叶影里的小木桥",
        "The valley comes into view": "山谷在眼前展开",
        "A little room to look further": "向更远处望一眼",
        "A pause above the valley": "在山谷上方，停一会儿",
        "A road through autumn": "把秋天骑进记忆里",
        "The road bends through the trees, with patches of sunlight crossing the way ahead. There is space to settle into the ride and notice how the colours change along the route. An ordinary stretch of road becomes a good reason to stay out a little longer.": "树影落在前方的路上，转过弯又是另一片秋色。骑行的节奏慢慢稳定下来，视线也有余地看得更远。这段路没有特别的目的地，却让人想再多骑一会儿。",
        "Trees, turns, and sunlight on the road ahead.": "前方有路，也有一路变化的秋色。",
        "Cycling": "骑行",
        "Into the tree-lined road": "骑进树影之间",
        "Light across the road": "光落在路上",
        "Around the next bend": "下一个转弯",
        "Autumn further ahead": "前方的秋色",
        "Ten seconds on the open road": "沿着前方的路，骑十秒",
        "The city, up close": "走进街道的日常",
        "People pass in both directions, with shop signs, café tables and old façades filling the view. There is plenty to notice without looking for a landmark. A few ordinary moments hold the energy of the street.": "人们迎面走来，又擦肩而过。店招、街边的咖啡桌和老建筑的立面，让视线总有停留的地方。不必专门寻找某个景点，街道原本热闹的样子，就值得留下。",
        "People, cafés, and a street full of details.": "人流、咖啡店，和看不完的街头细节。",
        "Citywalk": "城市漫步",
        "Street life": "街头日常",
        "The street comes to life": "迎面而来的街头日常",
        "Old façades above the shops": "店招上方的老建筑",
        "Passing the cafés": "经过街边咖啡店",
        "A moment among the crowd": "在人流中停一眼",
        "Ten seconds of everyday city life": "十秒钟的街头日常",
        "Slow moments stay with me.": "慢下来的片刻，记得更久。",
        "Quiet can feel like plenty.": "安静，也可以很充实。",
        "Sunlight. A reason to pause.": "一束阳光，让我停了一会儿。",
        "A little longer by the lake": "在湖边，再待一会儿",
        "Coffee, with time to spare": "留一点时间，喝杯咖啡",
        "The long way around": "绕远一点，也很好",
        "Fishing": "钓鱼",
        "Coffee": "咖啡",
        "Sketching": "随手画画",
        "A quiet morning is still a full morning.": "安静的上午，也可以很充实。",
        "Sunlight on the wall. I paused.": "阳光落在墙上，我停了一会儿。",
        "A line on the water, a tackle box within reach, and trees reflected across the lake. There was no need to fill the quiet. Sometimes the part worth keeping is simply having stayed a little longer.": "鱼线伸向水面，手边放着钓具，湖里映着树影。不必急着打破安静。有时候，值得记住的并不是收获了什么，而是愿意在这里多待一会儿。",
        "Coffee beside an open sketchbook, with light moving slowly across the room. A few lines on paper and a pause by the window made an ordinary morning feel like time well spent.": "咖啡放在摊开的速写本旁，光慢慢走过房间。纸上添了几笔，又在窗边停了一会儿。没有安排得很满的上午，也并没有被浪费。",
        "Tree-lined streets, brick doorways, and a table outside a café. Taking the longer route left room for small discoveries — the kind that rarely make a plan, but often make a day.": "树荫里的街道、砖墙边的门廊，还有咖啡馆外的一张桌子。绕远一点，就给小发现留出了位置。这些没有写进计划的片刻，反而让一天有了记忆点。",
        "Following the water": "沿着水边，慢一点",
        "The streets between stops": "拐进老街的小路",
        "Small things, worth a pause": "值得停一下的小事",
        "Taking the quieter path": "走一段安静的路",
        "Morning": "上午",
        "Afternoon": "下午",
        "Canal": "水乡",
        "Architecture": "建筑",
        "Exploring": "探索",
        "Details": "小细节",
        "Walking": "散步",
        "Willow branches, white walls, and a stretch of water beside the path. The walk never needed a destination: a few ordinary details were enough to make this part of the morning worth keeping.": "柳枝、白墙，还有小路旁的一段水面。这一程不急着抵达哪里，几个平常的细节，就让上午多了一些值得留下的画面。",
        "An old gateway opened onto quieter lanes, with plants and small objects gathered outside the shops. The places between the stops became a little story of their own.": "穿过老牌楼，沿着安静的街巷往里走。店门前的绿植和小物件，让原本只是途经的地方，也有了自己的故事。",
        "People passed beneath the old gateway while little stalls filled the street. Among the bigger sights, it was the close-up details that gave this walk its texture.": "牌楼下有人走过，街边的小摊让这段路热闹起来。比起远处的景致，近处这些细节，更让人记得这趟散步的样子。",
        "Tree-shaded steps and old streets offered two different rhythms for a walk. These small stretches of the route leave room to remember the day without turning every moment into an event.": "树荫下的石阶和老街，是两种不同的散步节奏。不是每一刻都要发生什么，这几段平常的路，也能把一天慢慢留下来。",
        "Some places make slowing down feel natural.": "有些地方，让慢下来变得很自然。",
        "A small detail can change the whole walk.": "一个小细节，就让整段路不一样了。",
        "A familiar path, a different kind of light.": "熟悉的路，也会有不一样的光。",
        "An unexpected little companion along the way.": "路上，遇见一位小小的同行者。",
        "Something small was worth a second look.": "有些小东西，值得再看一眼。",
        "Finding the quieter route": "总想走走的小路",
        "Water, old streets, and paths under trees. A demo collection of the details that make a walk feel like more than getting somewhere.": "水边、老街、树荫下的小路。这个演示系列把散步里的细节放在一起：走路，有时不只是为了到达。",
        "Earlier demo image": "早期演示图片",
    ]
}
