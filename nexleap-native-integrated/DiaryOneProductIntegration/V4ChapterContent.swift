import Foundation

enum V4ChapterEditor: String, Codable, Sendable {
    case product = "X02_PRODUCT_EDITOR_V08"
    case direct = "X02_DIRECT_VLM_CHAPTER_V01"

    init?(schema: String?, policy: String?) {
        switch (schema, policy) {
        case ("DIARY_ONE_X02_PRODUCT_PREVIEW_V01", "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08"): self = .product
        case ("DIARY_ONE_DIRECT_VLM_CHAPTER_V01", "DIRECT_VLM_GLOBAL_EDITOR_V01"): self = .direct
        default: return nil
        }
    }

    var revision: String { self == .direct ? "DIRECT_VLM_V01" : "REGION_ACTIVITY_THEME_GROUPS_V08_R6_06" }
    var maxFrames: Int { self == .direct ? 250 : V4UploadCapacity.maxFrames }
    var maxEvidenceBytes: Int { self == .direct ? 35 * 1_024 * 1_024 : V4UploadCapacity.maxEvidenceBytes }
    var maxRequestBytes: Int { (self == .direct ? 64 : 128) * 1_024 * 1_024 }
}

extension V4ChapterResult {
    var editor: V4ChapterEditor? { V4ChapterEditor(schema: schema_version, policy: editor_policy) }
}

/// Only saved, admitted copy reaches the frozen reading and search contracts.
enum V4ChapterContent {
    static func narrative(_ chapter: V4ChapterResult.Chapter) -> String {
        var seen = Set<String>()
        return ([chapter.story] + (chapter.theme_groups ?? []).map(\.description)).compactMap { value in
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
    static func validate(_ chapter: V4ChapterResult.Chapter, saved: V4SavedRevision, editor: V4ChapterEditor = .product) throws {
        for selected in chapter.selected_media {
            let id = selected.asset_id.lowercased()
            guard let asset = saved.assets.first(where: { $0.id.uuidString.lowercased() == id }) else {
                throw V4IntegrationError.invalidResponse
            }
            let direct = editor == .direct
            let frame = selected.representative_frame_id
            let binding = direct ? saved.directFrames?[frame] : nil
            if direct {
                guard let source = selected.source_asset_id, source == "asset_" + id || source == id,
                      saved.directFrames == nil || binding?.sourceID == source,
                      selected.evidence_frame_ids == [selected.representative_frame_id],
                      selected.media_kind == asset.kind.rawValue, ["HERO", "SUPPORT"].contains(selected.role) else {
                    throw V4IntegrationError.invalidResponse
                }
            }
            if asset.kind == .photo {
                guard binding != nil || frame == "frame_\(id)_00",
                      selected.start_ms == nil, selected.end_ms == nil,
                      !direct || (selected.range_basis == "STILL_IMAGE" && selected.focus_pts_ms == nil) else {
                    throw V4IntegrationError.invalidResponse
                }
            } else {
                guard binding != nil || frame.hasPrefix("frame_\(id)_"),
                      let focus = saved.frameTimesMS[selected.representative_frame_id], focus >= 0 else {
                    throw V4IntegrationError.invalidResponse
                }
                if direct, let durations = saved.videoDurationsMS {
                    let expected = selected.source_asset_id.flatMap { durations[$0] }
                    guard selected.end_ms == expected,
                          (selected.range_basis == "WHOLE_SOURCE_CLIP") == (expected != nil) else {
                        throw V4IntegrationError.invalidResponse
                    }
                }
                if direct && selected.range_basis == "EVIDENCE_ONLY_NO_VIDEO_RANGE" {
                    guard selected.start_ms == nil, selected.end_ms == nil, selected.focus_pts_ms == nil else {
                        throw V4IntegrationError.invalidResponse
                    }
                    continue
                }
                guard let start = selected.start_ms, let end = selected.end_ms,
                      start >= 0, end > start,
                      !direct || (selected.range_basis == "WHOLE_SOURCE_CLIP" && start == 0
                        && selected.focus_pts_ms == focus && focus <= end) else {
                    throw V4IntegrationError.invalidResponse
                }
            }
        }
    }
}
