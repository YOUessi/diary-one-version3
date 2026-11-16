import Foundation

/// Supplies existing detail models. The page owns playback and sharing controls.
struct V4DetailMediaBuilder: Sendable {
    typealias LiveRenderer = @Sendable (URL, String, Int, Int) async throws -> URL
    let renderLive: LiveRenderer

    func make(asset: RawAsset, selected: V4ChapterResult.Chapter.Media, source: URL?,
              editor: V4ChapterEditor = .product, posterFocusMS: Int? = nil) async throws -> MemoryMediaVM {
        try Task.checkCancellation()
        let original = source?.isFileURL == true ? source : nil
        let duration = asset.kind == .video ? asset.durationSeconds.flatMap {
            $0.isFinite && $0 > 0 && $0 < Double(Int.max) ? $0 : nil
        } : nil
        let identity = editor == .direct ? selected.representative_frame_id : selected.asset_id
        let focus = editor == .direct ? (selected.focus_pts_ms ?? posterFocusMS) : nil
        var value = MemoryMediaVM(id: identity, kind: asset.kind == .photo ? .photo : .originalVideo,
            url: original, captureLabel: Self.captureLabel(asset), capturedByYou: asset.source == .diaryOneManual,
            presentationKind: asset.kind == .photo ? .photo : .video, durationSeconds: duration, focusTimeMS: focus)
        guard asset.kind == .video, asset.source == .diaryOneAuto || (editor == .direct && selected.focus_pts_ms != nil),
              let original,
              let start = selected.start_ms, let end = selected.end_ms,
              let seconds = asset.durationSeconds,
              let range = try? V4ClipRange.live(startMS: start, endMS: end, sourceSeconds: seconds, focusMS: focus) else { return value }
        do {
            let clipStart = focus == nil ? start : range.startMS
            let clipEnd = focus == nil ? end : range.startMS + range.durationMS
            let clip = try await renderLive(original, asset.contentSHA256, clipStart, clipEnd)
            try Task.checkCancellation()
            guard clip.isFileURL else { throw V4IntegrationError.invalidLocalMedia }
            value = .init(id: identity, kind: .originalVideo, url: clip,
                captureLabel: Self.captureLabel(asset), capturedByYou: asset.source == .diaryOneManual, presentationKind: .live,
                durationSeconds: Double(range.durationMS) / 1000, focusTimeMS: focus.map { $0 - range.startMS })
            if editor == .direct, let width = asset.pixelWidth, let height = asset.pixelHeight, width > 0, height > 0 {
                value.aspectRatio = Double(width) / Double(height)
            }
        } catch is CancellationError { throw CancellationError() }
        catch V4IntegrationError.invalidLocalMedia {
            // Do not display a missing, changed or unbound source as the
            // original accepted by the published Chapter.
            return .init(id: identity, kind: .originalVideo, url: nil,
                captureLabel: Self.captureLabel(asset), capturedByYou: false,
                presentationKind: .video, durationSeconds: duration)
        }
        catch {
            // The original is still available. A failed export must not label
            // that full video as a successfully generated Live clip.
            return value
        }
        return value
    }

    static func captureLabel(_ asset: RawAsset) -> String? {
        guard asset.captureTimeTrust != .importFallback,
              let zoneSource = asset.captureTimeZoneSource,
              [CaptureTimeZoneSource.embeddedOffset, .locationDerived].contains(zoneSource),
              (-840...840).contains(asset.captureUTCOffsetMinutes),
              let zone = TimeZone(secondsFromGMT: asset.captureUTCOffsetMinutes * 60) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: asset.capturedAt)
    }
}
