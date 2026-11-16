import SwiftUI
import Photos
import AVFoundation

struct NexleapMediaSelection: Identifiable {
    let id = UUID()
    let media: DiaryMediaVM
    let title: String
    let source: CGRect
    var isRecap = false
    var hasAudio = true
    var poster: DiaryMediaVM? = nil
}

/// Captured media and Recap expand from their source. Chapter media stays inline.
struct NexleapMediaOverlay: View {
    let selection: NexleapMediaSelection
    let viewport: CGRect
    let onClose: () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var expanded = false
    @State private var closing = false
    @State private var busy = false
    @State private var muted = false
    @State private var message: String?
    @State private var sharedFile: MediaShareFile?
    @State private var mediaAspectRatio: CGFloat = 9.0 / 16.0
    @AccessibilityFocusState private var closeFocused: Bool
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }

    var body: some View {
        let mediaSize = DemoLayoutMetrics.mediaSize(aspectRatio: mediaAspectRatio,
            within: CGSize(width: min(DemoLayoutMetrics.available(viewport.width, subtracting: 32), 430),
                           height: DemoLayoutMetrics.available(viewport.height, subtracting: selection.isRecap && selection.hasAudio ? 224 : 180)))
        let width = mediaSize.width, height = mediaSize.height
        ZStack {
            Rectangle().fill(.ultraThinMaterial).overlay(Color.black.opacity(0.15))
                .opacity(expanded ? 1 : 0).ignoresSafeArea()
                .onTapGesture { close() }.accessibilityHidden(true)
            VStack(spacing: 12) {
                HStack {
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 18)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel(zh ? "关闭" : "Close").accessibilityFocused($closeFocused)
                        .accessibilityIdentifier("media.overlay.close")
                    Spacer()
                    Button { export(save: false) } label: { Image(systemName: "square.and.arrow.up").font(.system(size: 19)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel(zh ? "分享" : "Share").accessibilityIdentifier("media.overlay.share")
                    Button { export(save: true) } label: { Image(systemName: "square.and.arrow.down").font(.system(size: 19)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel(zh ? "保存到相册" : "Save to Photos").accessibilityIdentifier("media.overlay.save")
                }.buttonStyle(.plain).disabled(busy).zIndex(1)
                Group {
                    if selection.media.kind == .video {
                        DemoVideoPlayer(url: selection.media.url, pageActive: expanded && !closing && !busy && sharedFile == nil && scenePhase == .active,
                                        initialMuted: selection.isRecap, muted: $muted, poster: selection.poster)
                    } else { LocalMediaThumbnail(media: selection.media) }
                }
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("media.overlay.canvas")
                Text(selection.title).font(.d1Caption).lineLimit(2).multilineTextAlignment(.center)
                if selection.isRecap && selection.hasAudio {
                    Toggle(zh ? "原声" : "Original audio", isOn: Binding(get: { !muted }, set: { muted = !$0 }))
                        .font(.d1Description).tint(Color.d1TextPrimary).frame(maxWidth: 250)
                        .accessibilityIdentifier("recap.originalAudio")
                }
                if busy { Text(zh ? "正在准备…" : "Preparing…").font(.d1Caption) }
                if let message { Text(message).font(.d1Caption).multilineTextAlignment(.center).accessibilityIdentifier("media.overlay.result") }
            }
            .frame(width: width).foregroundStyle(Color.d1TextPrimary)
            .scaleEffect(expanded || reduceMotion ? 1 : max(0.1, selection.source.width / width))
            .offset(x: expanded || reduceMotion ? 0 : selection.source.midX - viewport.midX,
                    y: expanded || reduceMotion ? 0 : selection.source.midY - viewport.midY)
            .opacity(expanded ? 1 : 0)
        }
        .onAppear {
            muted = selection.isRecap
            withAnimation(reduceMotion ? .linear(duration: 0.1) : D1Motion.expand) { expanded = true }
            closeFocused = true
        }
        .task(id: selection.media.url) {
            let url = selection.media.url
            guard url.isFileURL else { return }
            if selection.media.kind == .photo, let image = UIImage(contentsOfFile: url.path), image.size.height > 0 {
                mediaAspectRatio = image.size.width / image.size.height
            } else if let asset = try? LocalVideoAsset.make(url),
                      let track = try? await asset.loadTracks(withMediaType: .video).first,
                      let size = try? await track.load(.naturalSize),
                      let transform = try? await track.load(.preferredTransform) {
                let rendered = CGRect(origin: .zero, size: size).applying(transform).size
                guard !Task.isCancelled, abs(rendered.height) > 0 else { return }
                mediaAspectRatio = abs(rendered.width / rendered.height)
            }
        }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .sheet(item: $sharedFile) { DemoActivitySheet(items: [$0.url]) }
    }

    private func close() {
        guard !busy, !closing else { return }
        closing = true
        withAnimation(reduceMotion ? .linear(duration: 0.1) : D1Motion.standard) { expanded = false }
        Task { try? await Task.sleep(for: .milliseconds(reduceMotion ? 100 : 240)); onClose() }
    }

    private func export(save: Bool) {
        guard !busy else { return }; busy = true; message = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let url = try await DemoExportService.export(selection.media, muted: selection.isRecap && muted)
                if !save { sharedFile = .init(url: url); return }
                let authorization = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                guard authorization == .authorized || authorization == .limited else {
                    message = zh ? "未获得保存权限。可在系统设置中允许添加照片。" : "Allow adding photos in Settings to save this moment."
                    return
                }
                try await PHPhotoLibrary.shared().performChanges {
                    if selection.media.kind == .video { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) }
                    else { PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url) }
                }
                message = zh ? "已保存到相册" : "Saved to Photos"
            } catch {
                message = zh ? "暂时无法完成，请重试。原素材未被修改。" : "Couldn’t complete this action. Try again; the source is unchanged."
            }
        }
    }
}

private struct MediaShareFile: Identifiable { let id = UUID(); let url: URL }
