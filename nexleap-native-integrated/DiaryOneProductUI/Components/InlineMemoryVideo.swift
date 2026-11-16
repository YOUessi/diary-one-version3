import SwiftUI
import UIKit
import AVFoundation

struct MediaFramesPreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Manual videos stay in their original material card. The page shares one driver.
struct InlineMemoryVideo: View {
    let media: MemoryMediaVM
    let controller: InlinePlaybackController
    var onShare: (() -> Void)? = nil
    @Environment(\.locale) private var locale
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    private var state: InlinePlaybackState { controller.state(for: media.id) }
    private var poster: DiaryMediaVM? { media.posterURL.map { .init(url: $0, kind: .photo) } ?? media.diaryMedia }
    private var showsControls: Bool { controller.activeMediaID == media.id && [.playing, .paused, .seeking, .ended].contains(state.phase) }

    var body: some View {
        ZStack {
            LocalMediaThumbnail(media: poster, unavailableLabel: zh ? "视频暂不可用" : "Video unavailable").accessibilityHidden(true)
            if controller.activeMediaID == media.id,
               [.preparing, .playing, .paused, .seeking, .ended].contains(state.phase),
               let player = controller.driver.player, player.currentItem != nil {
                DemoFillPlayerSurface(player: player).allowsHitTesting(false)
            }
            VStack {
                Spacer(minLength: 0)
                HStack {
                    DemoMediaWatermark(width: 78).opacity(0.86)
                    Spacer(minLength: 0)
                }.padding(.horizontal, 12).padding(.bottom, showsControls ? 92 : 12)
            }.allowsHitTesting(false)
            VStack {
                Spacer()
                if state.phase == .preparing {
                    ProgressView().tint(.white).padding(14).background(.black.opacity(0.4), in: Circle())
                } else if state.phase == .unavailable {
                    Text(zh ? "视频暂不可用" : "Video unavailable").font(.system(size: 13)).foregroundStyle(.white)
                } else {
                    Button {
                        if state.phase == .playing { controller.pause() }
                        else { Task { await controller.play(media) } }
                    } label: {
                        if [.poster, .paused].contains(state.phase) {
                            Image("NexleapVideoPlay1029").resizable().frame(width: 44, height: 44)
                        } else {
                            Image(systemName: state.phase == .playing ? "pause.fill" : "arrow.clockwise")
                                .font(.system(size: 19, weight: .medium)).foregroundStyle(.white)
                                .frame(width: 44, height: 44).background(.black.opacity(0.45), in: Circle())
                        }
                    }.buttonStyle(.plain)
                        .accessibilityLabel(zh ? (state.phase == .playing ? "暂停" : "播放视频") : (state.phase == .playing ? "Pause video" : "Play video"))
                        .accessibilityIdentifier("video.\(state.phase == .playing ? "pause" : state.phase == .failed ? "retry" : "play").\(media.id)")
                }
                if state.phase == .failed { Text(zh ? "播放失败，点击重试" : "Couldn’t play. Try again.").font(.system(size: 12)).foregroundStyle(.white).padding(8).background(.black.opacity(0.5), in: Capsule()) }
                Spacer()
            }
            if showsControls {
                VStack(spacing: 0) {
                    Spacer()
                    VStack(spacing: 0) {
                        HStack {
                            Text(Self.timeLabel(state.position) + " / " + (state.duration.map(Self.timeLabel) ?? "–:––"))
                                .font(.system(size: 12, weight: .medium)).monospacedDigit()
                                .accessibilityIdentifier("video.time.\(media.id)")
                            Spacer()
                            if media.hasAudio != false {
                                Button { controller.toggleMute(media.id) } label: {
                                    Image(systemName: state.muted ? "speaker.slash" : "speaker.wave.2").frame(width: 44, height: 44)
                                }.buttonStyle(.plain).accessibilityLabel(zh ? "切换原声" : "Toggle audio")
                                    .accessibilityIdentifier("video.mute.\(media.id)")
                            } else { Text(zh ? "无原声" : "No audio").font(.system(size: 11)) }
                        }.foregroundStyle(.white)
                        VideoSeekControl(mediaID: media.id, controller: controller,
                                         accessibilityTitle: zh ? "视频进度" : "Video position")
                            .frame(height: 44)
                    }.padding(.horizontal, 16)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
                }
            }
            if let onShare {
                ChapterMaterialActionButton(action: onShare).accessibilityIdentifier("demo.media.share." + media.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(6)
            }
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .background(GeometryReader { geometry in
            Color.clear.preference(key: MediaFramesPreferenceKey.self, value: [media.id: geometry.frame(in: .global)])
        })
        .task(id: media) {
            guard let url = media.url, url.isFileURL, FileManager.default.isReadableFile(atPath: url.path),
                  let asset = try? LocalVideoAsset.make(url) else { controller.markUnavailable(media.id); return }
            let duration = try? await asset.load(.duration).seconds
            guard !Task.isCancelled else { asset.cancelLoading(); return }
            if let duration { controller.recordMeasuredDuration(duration, for: media.id) }
        }
        .onDisappear { controller.setVisibility(0, for: media.id) }
    }
    static func timeLabel(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "–:––" }
        let value = Int(min(seconds, Double(Int.max / 2)))
        if value >= 3_600 { return String(format: "%d:%02d:%02d", value / 3_600, value / 60 % 60, value % 60) }
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

struct ChapterMaterialActionButton: View {
    let action: () -> Void
    @Environment(\.locale) private var locale
    var body: some View {
        Button(action: action) {
            Image(systemName: "square.and.arrow.up").font(.system(size: 18, weight: .regular))
                .foregroundStyle(.white).frame(width: 32, height: 32)
                .background(.black.opacity(0.35), in: Circle()).frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(locale.language.languageCode?.identifier == "zh" ? "分享或保存素材" : "Share or save this moment")
    }
}
private struct MediaTextActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.d1Action).foregroundStyle(Color.d1TextSecondary)
            .frame(minWidth: 104, minHeight: 44)
            .background(Color.d1BackgroundElevated, in: RoundedRectangle(cornerRadius: D1Radius.media))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

/// Native slider supplies drag cancellation and VoiceOver; the visible track stays 2 pt.
private struct VideoSeekControl: UIViewRepresentable {
    let mediaID: String
    let controller: InlinePlaybackController
    var accessibilityTitle = "Video position"
    func makeUIView(context: Context) -> SeekSlider {
        let slider = SeekSlider()
        slider.minimumValue = 0; slider.maximumValue = 1
        slider.minimumTrackTintColor = .white
        slider.maximumTrackTintColor = .white.withAlphaComponent(0.35)
        slider.tintColor = .white
        let transparentThumb = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
        slider.setThumbImage(transparentThumb, for: .normal)
        let dot = UIImage(systemName: "circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10))
        slider.setThumbImage(dot, for: .highlighted)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.begin), for: .touchDown)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.end), for: [.touchUpInside, .touchUpOutside])
        slider.addTarget(context.coordinator, action: #selector(Coordinator.cancel), for: .touchCancel)
        slider.accessibilityLabel = accessibilityTitle
        return slider
    }
    func updateUIView(_ slider: SeekSlider, context: Context) {
        context.coordinator.parent = self
        let state = controller.state(for: mediaID)
        if !slider.isTracking { slider.value = Float(state.fraction) }
        slider.isEnabled = state.duration != nil
            && [.poster, .playing, .paused, .seeking, .ended].contains(state.phase)
        slider.accessibilityValue = InlineMemoryVideo.timeLabel(state.position)
        slider.accessibilityLabel = accessibilityTitle
        slider.accessibilityIdentifier = "video.seek.\(mediaID)"
        slider.onAdjust = { forward in
            Task { await controller.adjustSeek(forward ? 5 : -5, for: mediaID) }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SeekSlider, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? D1Metric.contentReferenceWidth, height: 44)
    }
    @MainActor final class Coordinator: NSObject {
        var parent: VideoSeekControl
        init(_ parent: VideoSeekControl) { self.parent = parent }
        @objc func begin() { parent.controller.beginSeek(parent.mediaID) }
        @objc func changed(_ slider: UISlider) {
            parent.controller.updateSeek(Double(slider.value), for: parent.mediaID)
        }
        @objc func end() { Task { await parent.controller.finishSeek(parent.mediaID) } }
        @objc func cancel() { parent.controller.pause() }
    }
    final class SeekSlider: UISlider {
        var onAdjust: ((Bool) -> Void)?
        override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 44) }
        override var accessibilityFrame: CGRect {
            get { UIAccessibility.convertToScreenCoordinates(bounds, in: self) }
            set { super.accessibilityFrame = newValue }
        }
        override func trackRect(forBounds bounds: CGRect) -> CGRect {
            CGRect(x: 0, y: bounds.midY - 1, width: bounds.width, height: 2)
        }
        override func accessibilityIncrement() { onAdjust?(true) }
        override func accessibilityDecrement() { onAdjust?(false) }
    }
}
