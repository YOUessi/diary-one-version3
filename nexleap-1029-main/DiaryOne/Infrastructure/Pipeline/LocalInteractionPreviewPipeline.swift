import Foundation

actor LocalInteractionPreviewPipeline {
    static let pipelineVersion = "LOCAL_INTERACTION_PREVIEW_V0_1"

    func process(
        day: LocalDay,
        assets: [RawAsset],
        evidenceBundle: AppLibraryEvidenceBundle
    ) async throws -> DiaryDayResult {
        let ordered = assets
            .filter { $0.localDay == day }
            .sorted {
                if $0.capturedAt != $1.capturedAt { return $0.capturedAt < $1.capturedAt }
                return $0.selectionOrder < $1.selectionOrder
            }
        guard !ordered.isEmpty else { throw AppLibraryEvidenceError.noAssets }

        let moments = ordered.map { asset in
            DiaryMoment(
                id: momentID(asset.id, bundleID: evidenceBundle.id),
                rawAssetID: asset.id,
                mediaKind: asset.kind == .video ? .video5s : .photo,
                mediaReference: asset.relativeMediaPath,
                capturedAt: asset.capturedAt
            )
        }
        let momentByAsset = Dictionary(uniqueKeysWithValues: moments.map { ($0.rawAssetID, $0.id) })
        let buckets = representativeBuckets(ordered)
        var chapters: [DiaryChapter] = []
        var ahas: [DiaryAha] = []

        for (index, bucket) in buckets.enumerated() {
            let representatives = evenlySample(bucket, maximum: 5)
            let momentIDs = representatives.compactMap { momentByAsset[$0.id] }
            guard !momentIDs.isEmpty else { continue }
            if representatives.count >= 2 {
                let first = representatives[0]
                let last = representatives[representatives.count - 1]
                chapters.append(
                    DiaryChapter(
                        id: chapterID(index, bundleID: evidenceBundle.id),
                        title: chapterTitle(for: first.capturedAt, ordinal: index),
                        story: "A sequence of \(bucket.count) captured moments is assembled here for end-to-end interaction testing.",
                        timeLabel: timeRange(first.capturedAt, last.capturedAt),
                        tagIDs: [],
                        momentIDs: momentIDs,
                        heroMomentID: momentIDs[momentIDs.count / 2],
                        userNote: nil
                    )
                )
            } else if let only = representatives.first, let momentID = momentByAsset[only.id] {
                ahas.append(
                    DiaryAha(
                        id: ahaID(index, bundleID: evidenceBundle.id),
                        momentLine: "One moment held on its own.",
                        timeLabel: time(only.capturedAt),
                        tagIDs: [],
                        heroMomentID: momentID
                    )
                )
            }
        }

        let state: DiaryDayState = chapters.isEmpty
            ? (ahas.isEmpty ? .emptyDay : .highlightDay)
            : .chapterDay
        return DiaryDayResult(
            id: evidenceBundle.id.uuidString,
            day: day,
            revisionID: UUID().uuidString,
            pipelineVersion: Self.pipelineVersion,
            state: state,
            moments: moments,
            chapters: Array(chapters.prefix(4)),
            ahas: Array(ahas.prefix(3)),
            acceptedAt: Date()
        )
    }

    private func representativeBuckets(_ assets: [RawAsset]) -> [[RawAsset]] {
        let count = min(4, max(1, Int(ceil(Double(assets.count) / 5.0))))
        var buckets = Array(repeating: [RawAsset](), count: count)
        for (index, asset) in assets.enumerated() {
            let bucket = min(count - 1, index * count / assets.count)
            buckets[bucket].append(asset)
        }
        return buckets.filter { !$0.isEmpty }
    }

    private func evenlySample(_ assets: [RawAsset], maximum: Int) -> [RawAsset] {
        guard assets.count > maximum else { return assets }
        return (0..<maximum).map { index in
            let position = Int((Double(index) / Double(maximum - 1)) * Double(assets.count - 1))
            return assets[position]
        }
    }

    private func chapterTitle(for date: Date, ordinal: Int) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 5..<11: return ordinal == 0 ? "Morning fragments" : "Morning continued"
        case 11..<14: return "Midday movement"
        case 14..<18: return "Afternoon notes"
        case 18..<23: return "Evening echoes"
        default: return "Quiet hours"
        }
    }

    private func timeRange(_ start: Date, _ end: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("jm")
        return start == end
            ? formatter.string(from: start)
            : "\(formatter.string(from: start)) – \(formatter.string(from: end))"
    }

    private func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("jm")
        return formatter.string(from: date)
    }

    private func momentID(_ assetID: UUID, bundleID: UUID) -> String {
        "moment-\(bundleID.uuidString)-\(assetID.uuidString)"
    }

    private func chapterID(_ index: Int, bundleID: UUID) -> String {
        "chapter-\(bundleID.uuidString)-\(index)"
    }

    private func ahaID(_ index: Int, bundleID: UUID) -> String {
        "aha-\(bundleID.uuidString)-\(index)"
    }
}
