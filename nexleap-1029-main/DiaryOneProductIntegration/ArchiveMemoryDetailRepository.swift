import Foundation

actor ArchiveMemoryDetailRepository: MemoryDetailRepository {
    private let rawAssetStore: FileRawAssetStore
    private let diaryArchive: FileDiaryArchive

    init(rawAssetStore: FileRawAssetStore, diaryArchive: FileDiaryArchive) {
        self.rawAssetStore = rawAssetStore
        self.diaryArchive = diaryArchive
    }

    func detail(for reference: MemoryReference) async throws -> MemoryDetailVM? {
        let archive = try await diaryArchive.snapshot()
        guard let result = archive.results.first(where: {
            $0.id == reference.resultID && $0.revisionID == reference.revisionID
                && $0.day.rawValue == reference.dayID
        }), let chapter = result.chapters.first(where: { $0.id == reference.chapterID }) else {
            return nil
        }
        let raw = try await rawAssetStore.snapshot()
        let assets = Dictionary(raw.assets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let moments = Dictionary(result.moments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let selections: [(UUID, String?)]
        if let selected = chapter.selectedMedia {
            // An explicitly empty selection stays empty, even when historical moments exist.
            selections = selected.map { ($0.rawAssetID, $0.sourceMediaKind) }
        } else {
            selections = chapter.momentIDs.compactMap { moments[$0] }.map {
                ($0.rawAssetID, $0.mediaKind == .photo ? "PHOTO" : "VIDEO")
            }
        }
        var seen = Set<UUID>()
        var media: [MemoryMediaVM] = []
        for (id, declaredKind) in selections where seen.insert(id).inserted {
            let asset = assets[id]
            let kind: MemoryMediaSourceKind
            if let asset { kind = asset.kind == .photo ? .photo : .originalVideo }
            else if declaredKind == "VIDEO" { kind = .originalVideo }
            else if ["PHOTO", "IMAGE"].contains(declaredKind ?? "") { kind = .photo }
            else { kind = .unknown }
            var url: URL?
            if let asset { url = try? await rawAssetStore.mediaURL(for: asset) }
            media.append(MemoryMediaVM(
                id: id.uuidString, kind: kind, url: url,
                captureLabel: asset.flatMap(Self.captureLabel),
                capturedByYou: asset?.source == .diaryOneManual
            ))
        }
        let heroID = chapter.heroAssetID ?? moments[chapter.heroMomentID]?.rawAssetID
        var hero: DiaryMediaVM?
        if let heroID, let asset = assets[heroID],
           let url = try? await rawAssetStore.mediaURL(for: asset) {
            hero = DiaryMediaVM(url: url, kind: asset.kind == .video ? .video : .photo)
        }
        return MemoryDetailVM(
            reference: reference, title: chapter.title,
            dateLabel: Self.dateLabel(reference.dayID),
            timeLabel: chapter.timeLabel.isEmpty ? nil : chapter.timeLabel,
            tags: chapter.tagIDs.map {
                $0.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ").lowercased().capitalized
            },
            aiStory: chapter.story, heroMedia: hero, media: media
        )
    }

    private static func captureLabel(_ asset: RawAsset) -> String? {
        guard asset.captureTimeTrust != .importFallback else { return nil }
        guard let zone = TimeZone(secondsFromGMT: asset.captureUTCOffsetMinutes * 60) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = zone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: asset.capturedAt)
    }

    nonisolated static func dateLabel(_ day: String) -> String {
        let zone = TimeZone(secondsFromGMT: 0)!
        guard let date = LocalDay(rawValue: day).date(in: zone) else { return day }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = zone
        formatter.dateFormat = "MMM d, yyyy"
        return formatter.string(from: date)
    }
}
