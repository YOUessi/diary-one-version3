import AVFoundation
import SwiftUI

/// Silent local looping, elected by visible area within the owning Chapter.
struct DemoLoopingClip: View {
    let url: URL
    let viewport: CGRect
    var pageActive = true
    var showsLiveBadge = true
    var posterURL: URL? = nil
    var focusTimeMS: Int? = nil
    var mediaID: String? = nil
    @State private var queue: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    @State private var visible = false
    @State private var failed = false
    @State private var loading = false
    @State private var loadID = UUID()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.chapterLoopCoordinator) private var coordinator
    @Environment(\.locale) private var locale
    private var id: String { (showsLiveBadge ? "gallery-" : "cover-") + (mediaID ?? url.absoluteString) }
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    private var elected: Bool { coordinator == nil || (coordinator?.selectedID == id && coordinator?.suspended == false) }
    private var shouldPlay: Bool { visible && elected && pageActive && scenePhase == .active && !reduceMotion }
    private var poster: DiaryMediaVM {
        if let posterURL { return .init(url: posterURL, kind: .photo) }
        let candidate = url.deletingPathExtension().appendingPathExtension("jpg")
        return FileManager.default.isReadableFile(atPath: candidate.path) ? .init(url: candidate, kind: .photo) : .init(url: url, kind: .video, focusTimeMS: focusTimeMS)
    }
    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                LocalMediaThumbnail(media: poster)
                if let queue { DemoFillPlayerSurface(player: queue).allowsHitTesting(false) }
                if showsLiveBadge {
                    Text("LIVE").font(.system(size: 11, weight: .medium)).tracking(0.5)
                        .foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 5)
                        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 4)).padding(12)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(showsLiveBadge ? (zh ? "静音 Live 素材" : "Silent Live clip") : (zh ? "静音篇章预览" : "Silent chapter preview"))
            .accessibilityValue(shouldPlay ? (zh ? "静音播放中" : "Playing silently") : (zh ? "已暂停" : "Paused"))
            .accessibilityIdentifier("demo.loop." + url.deletingPathExtension().lastPathComponent)
            if failed {
                Button { failed = false; loadID = UUID(); Task { await prepare() } } label: {
                    Label(zh ? "重试" : "Try again", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium)).padding(12)
                        .background(.ultraThinMaterial, in: Capsule())
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("live.retry." + url.lastPathComponent)
            }
        }
        .clipped()
        .onGeometryChange(for: CGFloat.self) { geometry in
            let rect = geometry.frame(in: .global)
            let intersection = rect.intersection(viewport)
            return !intersection.isNull && rect.height > 0 ? intersection.height / rect.height : 0
        } action: { fraction in
            visible = fraction >= 0.5
            coordinator?.update(id, visibleFraction: fraction)
        }
        .task(id: loadID) { await prepare() }
        .onChange(of: shouldPlay) { _, play in if play { queue?.play() } else { queue?.pause() } }
        .onDisappear { coordinator?.remove(id); queue?.pause(); queue?.removeAllItems(); queue = nil; looper = nil; loadID = UUID() }
    }
    @MainActor private func prepare() async {
        guard queue == nil, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let asset = try LocalVideoAsset.make(url)
            let playable = try await asset.load(.isPlayable)
            let duration = try await asset.load(.duration).seconds
            guard !Task.isCancelled else { return }
            guard playable, duration.isFinite, duration > 0 else { throw LocalVideoError.unsupported }
            let player = AVQueuePlayer(); player.isMuted = true; player.allowsExternalPlayback = false
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: asset))
            queue = player; failed = false
            if shouldPlay { player.play() }
        } catch { if !Task.isCancelled { failed = true } }
    }
}

struct DemoFillPlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> InlineAVPlayerSurface.PlayerLayerView { .init() }
    func updateUIView(_ view: InlineAVPlayerSurface.PlayerLayerView, context: Context) {
        view.playerLayer.videoGravity = .resizeAspectFill; view.playerLayer.player = player
        view.backgroundColor = .clear
    }
    static func dismantleUIView(_ view: InlineAVPlayerSurface.PlayerLayerView, coordinator: ()) { view.playerLayer.player = nil }
}
