import Foundation

/// Only saved, admitted copy reaches the frozen reading and search contracts.
enum V4ChapterContent {
    static func narrative(_ chapter: V4ChapterResult.Chapter) -> String {
        var seen = Set<String>()
        return ([chapter.story] + chapter.theme_groups.map(\.description)).compactMap { value in
            let paragraph = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return !paragraph.isEmpty && seen.insert(paragraph).inserted ? paragraph : nil
        }.joined(separator: "\n\n")
    }

    static func searchNarrative(_ chapter: V4ChapterResult.Chapter) -> String {
        let full = narrative(chapter)
        guard let preview = chapter.preview_story?.trimmingCharacters(in: .whitespacesAndNewlines),
              !preview.isEmpty, !full.contains(preview) else { return full }
        return full + "\n\n" + preview
    }
}

/// A published frame must still belong to the exact original selected on phone.
enum V4ResultMediaBinding {
    static func validate(_ chapter: V4ChapterResult.Chapter, saved: V4SavedRevision) throws {
        for selected in chapter.selected_media {
            let id = selected.asset_id.lowercased()
            guard let asset = saved.assets.first(where: { $0.id.uuidString.lowercased() == id }) else {
                throw V4IntegrationError.invalidResponse
            }
            if asset.kind == .photo {
                guard selected.representative_frame_id == "frame_\(id)_00",
                      selected.start_ms == nil, selected.end_ms == nil else {
                    throw V4IntegrationError.invalidResponse
                }
            } else {
                guard selected.representative_frame_id.hasPrefix("frame_\(id)_"),
                      let focus = saved.frameTimesMS[selected.representative_frame_id], focus >= 0,
                      let start = selected.start_ms, let end = selected.end_ms,
                      start >= 0, end > start else {
                    throw V4IntegrationError.invalidResponse
                }
            }
        }
    }
}
