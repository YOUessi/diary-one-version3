import Foundation

struct V4ChapterResult: Codable, Sendable {
    let schema_version: String
    let editor_policy: String
    let session_id: String
    let bundle_manifest_sha256: String
    let delivery_state: String
    let chapters: [Chapter]
    var ahas: [Aha] = []
    struct Aha: Codable, Sendable {
        let id: String
        let story: String
        let selected_media: [Media]
        struct Media: Codable, Sendable { let asset_id: String }
    }
    struct Chapter: Codable, Sendable {
        let id: String
        let title: String
        let story: String
        let preview_story: String?
        let hero_asset_id: String
        let hero_frame_id: String
        let selected_media: [Media]
        let theme_groups: [Group]?
        var tags: [String]? = nil
        var selection_focus: SelectionFocus? = nil
        var region_id: String? = nil
        var recognized_places: [RecognizedPlace]? = nil
        var location_basis: LocationBasis? = nil

        struct RecognizedPlace: Codable, Equatable, Sendable {
            let id: String
            let name: String
        }
        enum LocationBasis: String, Codable, Sendable {
            case visualID = "VISUAL_ID"
            case gpsAndVisualID = "GPS_AND_VISUAL_ID"
            case gps = "GPS"
            case unknown = "UNKNOWN"
        }
        struct SelectionFocus: Codable, Sendable {
            let experience_kind: String
            let fact_ids: [String]
        }
        struct Media: Codable, Sendable {
            let asset_id: String
            let representative_frame_id: String
            let start_ms: Int?
            let end_ms: Int?
            var source_asset_id: String? = nil
            var evidence_frame_ids: [String]? = nil
            var media_kind: String? = nil
            var role: String? = nil
            var focus_pts_ms: Int? = nil
            var range_basis: String? = nil
        }
        struct Group: Codable, Sendable {
            let id: String
            let theme_key: String
            let asset_ids: [String]
            let description: String
        }
    }
}

extension V4ChapterResult {
    private enum CodingKeys: String, CodingKey {
        case schema_version, editor_policy, session_id, bundle_manifest_sha256, delivery_state, chapters, ahas
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schema_version = try values.decode(String.self, forKey: .schema_version)
        editor_policy = try values.decode(String.self, forKey: .editor_policy)
        session_id = try values.decode(String.self, forKey: .session_id)
        bundle_manifest_sha256 = try values.decode(String.self, forKey: .bundle_manifest_sha256)
        delivery_state = try values.decode(String.self, forKey: .delivery_state)
        chapters = try values.decode([Chapter].self, forKey: .chapters)
        // Previously saved integrated revisions omitted Ahas entirely.
        // Preserve those accepted Chapters when upgrading this local adapter.
        ahas = try values.decodeIfPresent([Aha].self, forKey: .ahas) ?? []
    }
}

struct V4JobResponse: Decodable, Sendable {
    let job_id: String
    let day_revision_id: String
    let status: String
    let result: V4ChapterResult?
    let publish: Publication?
    struct Publication: Decodable, Sendable {
        let publish_admit: Bool
        let input_bound: Bool
        let is_mock_fallback: Bool
        let session_id: String
        let bundle_manifest_sha256: String
    }
}

extension V4JobResponse {
    private enum CodingKeys: String, CodingKey { case job_id, day_revision_id, status, result, publish }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        job_id = try values.decode(String.self, forKey: .job_id)
        day_revision_id = try values.decode(String.self, forKey: .day_revision_id)
        status = try values.decode(String.self, forKey: .status)
        // Failed jobs can carry diagnostic objects or blocked partial results.
        // They are not publishable Chapter payloads and must still terminate
        // polling so the saved input can be retried explicitly.
        if status == "succeeded" {
            result = try values.decodeIfPresent(V4ChapterResult.self, forKey: .result)
            publish = try values.decodeIfPresent(Publication.self, forKey: .publish)
        } else {
            result = nil
            publish = nil
        }
    }
}

/// One atomic envelope per revision. Never relabel an old detail reference as latest.
struct V4SavedRevision: Codable, Sendable {
    let scope: String
    let day: String
    let revisionID: String
    let jobID: String
    let sessionID: String
    let manifestSHA256: String
    let createdAt: Date
    let assets: [RawAsset]
    let mediaURLs: [String: URL]
    let frameTimesMS: [String: Int]
    var result: V4ChapterResult?
    var status: String
    var submissionEditor: V4ChapterEditor? = nil
    var videoDurationsMS: [String: Int]? = nil
    var directFrames: [String: SubmittedFrame]? = nil
    struct SubmittedFrame: Codable, Sendable {
        let sourceID: String
        let index: Int
        let sha256: String
    }
}

actor V4ChapterRepository: DiaryRepository, MemoryDetailRepository, ChapterSearchSource {
    private let root: URL
    private let scope: String
    private let derivatives: V4DerivedMediaCache
    private let notes: any UserStoryStore
    private let recaps: V4DailyRecapService?
    private let preparationRoot: URL?
    private var suspended = false
    private let liveRenderer: V4DetailMediaBuilder.LiveRenderer?
    private let bundledAlbum: V4BundledAlbum?
    private let fixedNow: Date?
    private var todayID: String { LocalDay(date: fixedNow ?? Date(), timeZone: .current).rawValue }
    init(root: URL, scope: String, notes: any UserStoryStore = PreviewUserStoryStore(), recaps: V4DailyRecapService? = nil,
         preparationRoot: URL? = nil, liveRenderer: V4DetailMediaBuilder.LiveRenderer? = nil, fixedNow: Date? = nil,
         bundledAlbum: V4BundledAlbum? = nil) {
        self.root = root; self.scope = scope
        self.derivatives = V4DerivedMediaCache(root: root.appendingPathComponent("DerivedMedia"))
        self.notes = notes
        self.recaps = recaps
        self.preparationRoot = preparationRoot
        self.liveRenderer = liveRenderer
        self.fixedNow = fixedNow
        self.bundledAlbum = bundledAlbum
    }

    func suspendAndWait() async {
        suspended = true
        await derivatives.suspendAndWait()
    }
    func resume() async {
        await derivatives.resume()
        suspended = false
    }
    private func file(_ revision: String) throws -> URL {
        guard UUID(uuidString: revision) != nil else { throw V4IntegrationError.invalidResponse }
        return root.appendingPathComponent(revision + ".json")
    }
    func save(_ value: V4SavedRevision) throws {
        guard value.scope == scope else { throw V4IntegrationError.unauthorized }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(value).write(to: file(value.revisionID), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func revisions() throws -> [V4SavedRevision] {
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        return try files.filter { $0.pathExtension == "json" }.map {
            let saved = try JSONDecoder().decode(V4SavedRevision.self, from: Data(contentsOf: $0))
            guard saved.scope == scope else { throw V4IntegrationError.unauthorized }
            return saved
        }.sorted(by: V4JobRecovery.precedes)
    }
    @discardableResult func accept(_ response: V4JobResponse, expected: V4SavedRevision) throws -> String {
        guard expected.scope == scope, response.job_id == expected.jobID,
              response.day_revision_id == expected.revisionID else { throw V4IntegrationError.invalidResponse }
        // Polling may have suspended after taking its snapshot. Always use the
        // durable envelope, not the caller's possibly older status or result.
        let destination = try file(expected.revisionID)
        var next = expected
        if FileManager.default.fileExists(atPath: destination.path) {
            let stored = try JSONDecoder().decode(V4SavedRevision.self, from: Data(contentsOf: destination))
            guard stored.scope == scope, stored.day == expected.day,
                  stored.revisionID == expected.revisionID, stored.jobID == expected.jobID,
                  stored.sessionID == expected.sessionID, stored.manifestSHA256 == expected.manifestSHA256,
                  stored.assets == expected.assets, stored.mediaURLs == expected.mediaURLs,
                  stored.frameTimesMS == expected.frameTimesMS, stored.createdAt == expected.createdAt else {
                throw V4IntegrationError.invalidResponse
            }
            next = stored
        }
        let apply = try V4JobTransition.shouldApply(current: next.status, incoming: response.status)
        if response.status == "succeeded" {
            guard let result = response.result, let publish = response.publish,
                  publish.publish_admit, publish.input_bound, !publish.is_mock_fallback,
                  publish.session_id == expected.sessionID,
                  publish.bundle_manifest_sha256 == expected.manifestSHA256,
                  result.bundle_manifest_sha256 == expected.manifestSHA256,
                  let editor = result.editor, next.submissionEditor == nil || next.submissionEditor == editor,
                  result.session_id == expected.sessionID,
                  ["READY_PRIMARY_COPY", "READY_WITH_ITEM_BLOCKS", "NO_GROUNDED_MEMORY"].contains(result.delivery_state)
            else { throw V4IntegrationError.invalidResponse }
            let assets = Set(expected.assets.map { $0.id.uuidString.lowercased() })
            guard Set(result.chapters.map(\.id)).count == result.chapters.count else { throw V4IntegrationError.invalidResponse }
            var publishedFrames = Set<String>()
            if editor == .direct {
                guard result.delivery_state == "READY_PRIMARY_COPY", result.ahas.isEmpty else { throw V4IntegrationError.invalidResponse }
            }
            for chapter in result.chapters {
                try V4ResultMediaBinding.validate(chapter, saved: expected, editor: editor)
                let ids = chapter.selected_media.map { $0.asset_id.lowercased() }
                guard !ids.isEmpty, Set(ids).isSubset(of: assets),
                      chapter.selected_media.contains(where: { $0.asset_id.lowercased() == chapter.hero_asset_id.lowercased()
                        && $0.representative_frame_id == chapter.hero_frame_id }) else { throw V4IntegrationError.invalidResponse }
                if editor == .product {
                    guard Set(ids).count == ids.count, let groups = chapter.theme_groups, !groups.isEmpty,
                          groups.flatMap(\.asset_ids).map({ $0.lowercased() }) == ids,
                          Set(groups.map(\.id)).count == groups.count else { throw V4IntegrationError.invalidResponse }
                } else {
                    let heroes = chapter.selected_media.filter { $0.role == "HERO" }
                    guard chapter.selected_media.count <= 10, heroes.count == 1,
                          heroes[0].representative_frame_id == chapter.hero_frame_id,
                          heroes[0].asset_id == chapter.hero_asset_id else { throw V4IntegrationError.invalidResponse }
                    for media in chapter.selected_media {
                        guard publishedFrames.insert(media.representative_frame_id).inserted else { throw V4IntegrationError.invalidResponse }
                    }
                }
            }
            guard Set(result.ahas.map(\.id)).count == result.ahas.count else { throw V4IntegrationError.invalidResponse }
            for aha in result.ahas {
                guard !aha.story.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      aha.selected_media.count == 1,
                      aha.selected_media.allSatisfy({ assets.contains($0.asset_id.lowercased()) })
                else { throw V4IntegrationError.invalidResponse }
            }
            next.result = result
        }
        guard ["pending", "processing", "succeeded", "failed"].contains(response.status) else { throw V4IntegrationError.invalidResponse }
        guard apply else { return next.status }
        next.status = response.status
        try save(next)
        return next.status
    }
    private func latest() throws -> [String: V4SavedRevision] {
        // A pending/failed replacement never erases an already accepted day.
        var result: [String: V4SavedRevision] = [:]
        for revision in try revisions() where revision.status == "succeeded" && revision.result != nil {
            if result[revision.day] == nil { result[revision.day] = revision }
        }
        return result
    }
    func acceptedRevisions() throws -> [V4SavedRevision] {
        try latest().values.sorted { $0.day > $1.day }
    }
    private func activeDays(_ revisions: [V4SavedRevision]) throws -> Set<String> {
        var days = Set(revisions.filter { ["pending", "processing"].contains($0.status) }.map(\.day))
        guard let preparationRoot, FileManager.default.fileExists(atPath: preparationRoot.path) else { return days }
        struct Header: Decodable { let scope: String; let revisionID: String }
        for file in try FileManager.default.contentsOfDirectory(at: preparationRoot, includingPropertiesForKeys: nil)
            where file.pathExtension == "json" {
            let header = try JSONDecoder().decode(Header.self, from: Data(contentsOf: file))
            guard header.scope == scope else { throw V4IntegrationError.unauthorized }
            guard UUID(uuidString: header.revisionID) != nil else { throw V4IntegrationError.invalidResponse }
            let day = file.deletingPathExtension().lastPathComponent
            guard LocalDay(rawValue: day).date(in: .current) != nil else { throw V4IntegrationError.invalidResponse }
            // Submitted jobs have their own status. A leftover intent from a
            // crash must not make a finished/failed task look active forever.
            if !revisions.contains(where: { $0.revisionID == header.revisionID }) { days.insert(day) }
        }
        return days
    }
    func overview() async throws -> DiaryOverviewVM {
        let today = todayID
        let revisions = try revisions(), latest = try latest()
        let active = try activeDays(revisions)
        var activities = latest.filter { $0.key <= today && Self.hasContent($0.value) }
            .mapValues { _ in DiaryCalendarActivityVM.memory }
        if let album = bundledAlbum, album.day <= today { activities[album.day] = .memory }
        for day in active where day <= today { activities[day] = .preparing }
        return .init(todayID: today, today: await makeDay(today, latest[today], preparing: active.contains(today)), calendarActivities: activities)
    }
    private static func hasContent(_ saved: V4SavedRevision) -> Bool {
        !(saved.result?.chapters.isEmpty ?? true) || !(saved.result?.ahas.isEmpty ?? true)
    }
    func history(before cursor: String?, limit: Int) async throws -> DiaryHistoryPageVM {
        guard limit > 0 else { return .init(days: [], nextCursor: nil) }
        if let cursor, !V4JobRecovery.isValidDay(cursor) { throw V4IntegrationError.invalidResponse }
        let latest = try latest(), active = try activeDays(revisions()), today = todayID
        let populated = latest.filter { Self.hasContent($0.value) }.keys
        let days = Set(populated).union(active).union(bundledAlbum.map { [$0.day] } ?? []).sorted(by: >)
            .filter { $0 < today && (cursor == nil || $0 < cursor!) }
        let page = Array(days.prefix(min(limit, 100)))
        var models: [DiaryDayVM] = []
        for day in page { models.append(await makeDay(day, latest[day], preparing: active.contains(day))) }
        return .init(days: models, nextCursor: page.count < days.count ? page.last : nil)
    }
    func day(id: String) async throws -> DiaryDayVM? {
        guard LocalDay(rawValue: id).date(in: .current) != nil else { return nil }
        let active = try activeDays(revisions())
        return await makeDay(id, try latest()[id], preparing: active.contains(id))
    }
    private func makeDay(_ day: String, _ saved: V4SavedRevision?, preparing: Bool = false) async -> DiaryDayVM {
        let chapters = saved?.result?.chapters ?? []
        var items = bundledAlbum.flatMap { $0.day == day ? $0.feed : nil } ?? []
        if let saved {
            for chapter in chapters {
                items.append(.chapter(.init(id: chapter.id, timeLabel: nil, title: chapter.title, tags: displayTags(chapter), story: chapter.story,
                    heroMedia: hero(chapter, saved), reference: reference(chapter, saved), previewText: chapter.preview_story,
                    heroLoopURL: await heroLoop(chapter, saved))))
            }
            for aha in saved.result?.ahas ?? [] {
                let sourceID = aha.selected_media.first?.asset_id.lowercased()
                let asset = saved.assets.first { $0.id.uuidString.lowercased() == sourceID }
                var media: DiaryMediaVM?
                if let asset, let url = saved.mediaURLs[asset.id.uuidString.lowercased()], url.isFileURL {
                    media = .init(url: url, kind: asset.kind == .photo ? .photo : .video)
                }
                items.append(.smallMemory(.init(id: aha.id, text: aha.story, media: media)))
            }
        }
        var model = DiaryDayVM(id: day, heading: "Life", dateLabel: ArchiveMemoryDetailRepository.dateLabel(day),
            canShare: !chapters.isEmpty,
            presentationState: preparing ? (items.isEmpty ? .preparing : .readyWhilePreparing) :
                (items.isEmpty ? (day == todayID ? (saved == nil ? .noRecordings : .zeroCurated) : .emptyPastDay) : .ready),
            items: items)
        if let saved, let recaps, let recap = try? await recaps.published(saved) { model.recap = recap }
        return model
    }
    private func reference(_ chapter: V4ChapterResult.Chapter, _ saved: V4SavedRevision) -> MemoryReference {
        .init(dayID: saved.day, resultID: saved.jobID, revisionID: saved.revisionID, chapterID: chapter.id)
    }
    private func displayTags(_ chapter: V4ChapterResult.Chapter) -> [String] {
        var tags = (chapter.tags ?? []).map { ($0.split(separator: ".").last.map(String.init) ?? $0)
            .replacingOccurrences(of: "_", with: " ").lowercased().capitalized }
        guard let places = chapter.recognized_places, !places.isEmpty else { return tags }
        let copy = [chapter.title, chapter.preview_story ?? "", V4ChapterContent.narrative(chapter)]
        for place in places {
            let name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !copy.contains(where: { $0.localizedCaseInsensitiveContains(name) }),
                  !tags.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { continue }
            tags.append(name)
        }
        return tags
    }
    private func hero(_ chapter: V4ChapterResult.Chapter, _ saved: V4SavedRevision) -> DiaryMediaVM? {
        guard let asset = saved.assets.first(where: { $0.id.uuidString.lowercased() == chapter.hero_asset_id.lowercased() }),
              let url = saved.mediaURLs[asset.id.uuidString.lowercased()], url.isFileURL else { return nil }
        return .init(url: url, kind: asset.kind == .photo ? .photo : .video,
                     focusTimeMS: saved.result?.editor == .direct ? saved.frameTimesMS[chapter.hero_frame_id] : nil)
    }
    private func heroLoop(_ chapter: V4ChapterResult.Chapter, _ saved: V4SavedRevision) async -> URL? {
        guard let asset = saved.assets.first(where: { $0.id.uuidString.lowercased() == chapter.hero_asset_id.lowercased() }),
              asset.kind == .video, let source = saved.mediaURLs[asset.id.uuidString.lowercased()],
              let time = saved.frameTimesMS[chapter.hero_frame_id] else { return nil }
        return try? await derivatives.hero(source: source, sourceHash: asset.contentSHA256, focusMS: time)
    }
    func detail(for reference: MemoryReference) async throws -> MemoryDetailVM? {
        try Task.checkCancellation()
        guard !suspended else { throw CancellationError() }
        if let detail = bundledAlbum?.details.first(where: { $0.reference == reference }) { return detail }
        guard let saved = try revisions().first(where: { $0.day == reference.dayID && $0.jobID == reference.resultID && $0.revisionID == reference.revisionID }),
              let chapter = saved.result?.chapters.first(where: { $0.id == reference.chapterID }) else { return nil }
        guard saved.status == "succeeded" else { return nil }
        guard let editor = saved.result?.editor else { throw V4IntegrationError.invalidResponse }
        try V4ResultMediaBinding.validate(chapter, saved: saved, editor: editor)
        let cache = derivatives
        let builder = V4DetailMediaBuilder(renderLive: liveRenderer ?? { source, hash, start, end in
            try await cache.live(source: source, sourceHash: hash, startMS: start, endMS: end)
        })
        var media: [MemoryMediaVM] = []
        for selected in chapter.selected_media {
            try Task.checkCancellation()
            guard !suspended else { throw CancellationError() }
            guard let asset = saved.assets.first(where: { $0.id.uuidString.lowercased() == selected.asset_id.lowercased() }) else {
                throw V4IntegrationError.invalidResponse
            }
            media.append(try await builder.make(asset: asset, selected: selected,
                source: saved.mediaURLs[asset.id.uuidString.lowercased()], editor: editor,
                posterFocusMS: saved.frameTimesMS[selected.representative_frame_id]))
        }
        try Task.checkCancellation()
        guard !suspended else { throw CancellationError() }
        // The approved screen has one narrative area. Preserve its layout while
        // passing theme descriptions as paragraphs in that existing area.
        let story = V4ChapterContent.narrative(chapter)
        return .init(reference: reference, title: chapter.title, dateLabel: ArchiveMemoryDetailRepository.dateLabel(saved.day),
            timeLabel: nil, tags: displayTags(chapter), aiStory: story, heroMedia: hero(chapter, saved), media: media,
            heroLoopURL: await heroLoop(chapter, saved))
    }
    func snapshot() async throws -> ChapterSearchSourceSnapshot {
        var documents: [ChapterSearchDocument] = []
        for saved in try latest().values.sorted(by: { $0.day > $1.day }) {
            for chapter in saved.result?.chapters ?? [] {
                let ref = reference(chapter, saved)
                let note = try await notes.load(for: ref)
                var texts: [ChapterSearchText] = [.init(origin: .title, text: chapter.title),
                    .init(origin: .aiStory, text: V4ChapterContent.searchNarrative(chapter))]
                texts += displayTags(chapter).map { .init(origin: .tag, text: $0) }
                if let text = note.text { texts.append(.init(origin: .yourStory, text: text)) }
                documents.append(.init(reference: ref, pipelineVersion: saved.result?.editor?.rawValue ?? V4ChapterEditor.product.rawValue,
                    recordedMode: nil, savedStoryVersion: note.version, texts: texts))
            }
        }
        if let bundledAlbum { documents += try await bundledAlbum.documents(notes: notes) }
        return .init(documents: documents)
    }
}
