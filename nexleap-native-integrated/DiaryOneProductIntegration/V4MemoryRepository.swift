import Foundation

/// Value snapshot injected into the frozen Memory page. Records are not habits.
struct V4MemoryRepository: MemoryRepository, Sendable {
    let calendar = MemoryCalendarVM(monthLabel: "", leadingBlankCount: 0, days: [])
    let diaryDays: [DiaryDayVM] = []
    let capturedByYou: [CapturedItemVM]
    let topics: [TopicVM] = []
    let lifestyleSeries: [LifestyleSeriesVM]

    static let empty = V4MemoryRepository(capturedByYou: [], lifestyleSeries: [])

    static func build(revisions: [V4SavedRevision], assets: [RawAsset], urls: [UUID: URL], chinese: Bool) -> Self {
        // Library imports never become hardware manual captures.
        let captures = assets.filter { $0.source == .diaryOneManual }.sorted {
            $0.capturedAt != $1.capturedAt ? $0.capturedAt > $1.capturedAt : $0.id.uuidString < $1.id.uuidString
        }.compactMap { asset -> CapturedItemVM? in
            guard let url = urls[asset.id], url.isFileURL else { return nil }
            return .init(id: asset.id.uuidString.lowercased(), source: .manualCapture,
                mediaKind: asset.kind == .photo ? .photo : .video,
                accessibilityLabel: chinese ? "手动记录 · \(asset.localDay.rawValue)" : "Manual capture · \(asset.localDay.rawValue)",
                media: .init(url: url, kind: asset.kind == .photo ? .photo : .video))
        }
        let names: [String: (String, String)] = [
            "CYCLING": ("骑行记录", "Cycling records"), "CITYWALK": ("城市漫步记录", "Citywalk records"),
            "NATURE_WALK": ("自然步行记录", "Nature walk records"), "COOKING": ("烹饪记录", "Cooking records"),
            "FISHING": ("钓鱼记录", "Fishing records"), "FLY_FISHING": ("飞钓记录", "Fly fishing records"),
            "KAYAK_FISHING": ("皮划艇钓鱼记录", "Kayak fishing records")
        ]
        var groups: [String: [LifestyleEvidenceVM]] = [:]
        for saved in revisions where saved.status == "succeeded" {
            for chapter in saved.result?.chapters ?? [] {
                guard let focus = chapter.selection_focus, !focus.fact_ids.isEmpty,
                      names[focus.experience_kind] != nil else { continue }
                let asset = saved.assets.first { $0.id.uuidString.lowercased() == chapter.hero_asset_id.lowercased() }
                let url = asset.flatMap { saved.mediaURLs[$0.id.uuidString.lowercased()] }
                let cover: DiaryMediaVM? = asset.flatMap { asset in
                    guard let url, url.isFileURL else { return nil }
                    return .init(url: url, kind: asset.kind == .photo ? .photo : .video)
                }
                groups[focus.experience_kind, default: []].append(.init(memoryID: chapter.id,
                    dayID: saved.day, title: chapter.title,
                    reference: .init(dayID: saved.day, resultID: saved.jobID, revisionID: saved.revisionID, chapterID: chapter.id), cover: cover))
            }
        }
        let series = groups.keys.sorted().compactMap { key -> LifestyleSeriesVM? in
            let evidence = groups[key]!.sorted { $0.dayID != $1.dayID ? $0.dayID > $1.dayID : $0.memoryID < $1.memoryID }
            // Cross-date, input-bound structured classifications; never tag-only
            // grouping or fabricated frequency/distance/preference measurements.
            guard Set(evidence.map(\.dayID)).count >= 2, let name = names[key] else { return nil }
            return .init(id: "v4-records-" + key.lowercased(), title: chinese ? name.0 : name.1,
                summary: chinese ? "汇集已有记录中不同日期的相关篇章，仅反映已记录的经历，不代表完整活动频率或个人偏好。" :
                    "Related chapters across recorded dates. These records do not establish your full activity frequency or preferences.",
                evidence: evidence, cover: evidence.first?.cover,
                rangeLabel: evidence.last!.dayID + " ~ " + evidence.first!.dayID)
        }
        return .init(capturedByYou: captures, lifestyleSeries: series)
    }
}
