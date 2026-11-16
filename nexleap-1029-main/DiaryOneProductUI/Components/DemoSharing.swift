import AVFoundation
import Photos
import SwiftUI
import UIKit

struct DemoShareRequest: Identifiable {
    let id = UUID()
    let title: String
    let text: String
    let media: DiaryMediaVM
    var silentVideoURL: URL? = nil
    var initialOriginalAudio = false
}
private struct DemoShareItems: Identifiable {
    let id = UUID()
    let file: URL
    let text: String
}

/// One material corner action opens this short sheet. Actual completion is reported
/// only by Photos / the system activity callback; cancellation is never success.
struct DemoSharePanel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let request: DemoShareRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var items: DemoShareItems?
    @State private var busy = false
    @State private var message: String?
    @State private var originalAudio = false
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    private var selectedMedia: DiaryMediaVM {
        if let silent = request.silentVideoURL, !originalAudio { return .init(url: silent, kind: .video) }
        return request.media
    }
    private var compactHeight: CGFloat {
        // Sheet detent excludes the iPhone's 34 pt bottom safe area: 206 + 34
        // matches the 240 pt Figma action sheet. Extra states need real space.
        206 + (request.silentVideoURL == nil ? 0 : 56) + (busy || message != nil ? 64 : 0)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(zh ? "这一刻" : "This moment").font(.d1SectionTitle)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel(zh ? "关闭" : "Close").accessibilityIdentifier("demo.share.close")
            }.frame(height: 44).padding(.bottom, 25)
            if request.silentVideoURL != nil {
                Toggle(zh ? "保留原声" : "Original audio", isOn: $originalAudio)
                    .font(.d1Body).tint(Color.d1TextPrimary).disabled(busy).padding(.bottom, 12)
                    .accessibilityIdentifier("demo.share.audio")
            }
            row(zh ? "分享" : "Share", icon: "square.and.arrow.up", id: "demo.share.system") { prepare(save: false) }
                .padding(.bottom, 4)
            row(zh ? "保存到相册" : "Save to Photos", icon: "square.and.arrow.down", id: "demo.share.save") { prepare(save: true) }
            if busy { ProgressView(zh ? "正在准备…" : "Preparing…").font(.d1Caption).padding(.top, 12) }
            if let message { Text(message).font(.d1Caption).foregroundStyle(Color.d1TextSecondary).fixedSize(horizontal: false, vertical: true).padding(.top, 12).accessibilityIdentifier("demo.share.result") }
            Spacer(minLength: 0)
        }.padding(.horizontal, 20).padding(.top, 18)
            .foregroundStyle(Color.d1TextPrimary).background(Color.d1BackgroundElevated)
            .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(compactHeight), .medium])
            .presentationDragIndicator(.visible).presentationCornerRadius(24)
            .presentationBackground(Color.d1BackgroundElevated)
            .interactiveDismissDisabled(busy)
            .onAppear { originalAudio = request.initialOriginalAudio }
            .sheet(item: $items) { value in
                DemoActivitySheet(items: value.text.isEmpty ? [value.file] : [value.file, value.text]) { completed, error in
                    if error != nil { message = zh ? "暂时无法分享，请重试。" : "Couldn’t share. Try again." }
                    else if completed { message = zh ? "分享完成。" : "Shared." }
                }
            }
    }
    private func row(_ text: String, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.system(size: 20)).frame(width: 20)
                Text(text).font(.d1Body)
                Spacer(minLength: 0)
            }.padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(busy).accessibilityIdentifier(id)
    }
    private func prepare(save: Bool) {
        guard !busy else { return }
        busy = true; message = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let file = try await DemoExportService.export(selectedMedia, muted: request.silentVideoURL != nil && !originalAudio)
                if save {
                    try await DemoExportService.saveToPhotos(file, kind: selectedMedia.kind)
                    message = zh ? "已保存到相册。" : "Saved to Photos."
                } else {
                    // Personal notes are never appended implicitly.
                    items = .init(file: file, text: request.text)
                }
            } catch DemoExportError.photoPermissionDenied {
                message = zh ? "请在系统设置中允许添加照片，然后重试。" : "Allow adding photos in Settings, then try again."
            } catch {
                message = zh ? "暂时无法完成，请重试。原素材未被修改。" : "Couldn’t complete this action. Try again; the source is unchanged."
            }
        }
    }
}

struct DemoActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    var completion: ((Bool, Error?) -> Void)? = nil
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, done, _, error in completion?(done, error) }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct DemoVideoPlayer: View {
    let url: URL
    var pageActive = true
    var initialMuted = false
    var muted: Binding<Bool>? = nil
    var poster: DiaryMediaVM? = nil
    @State private var playback = InlinePlaybackController()
    @State private var measuredAudio: Bool?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    private var media: MemoryMediaVM { .init(id: url.absoluteString, kind: .originalVideo, url: url, captureLabel: nil, capturedByYou: false) }
    private var state: InlinePlaybackState { playback.state(for: media.id) }
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    var body: some View {
        ZStack {
            LocalMediaThumbnail(media: poster ?? .init(url: url, kind: .video)).allowsHitTesting(false)
            if playback.activeMediaID == media.id, let player = playback.driver.player {
                DemoFillPlayerSurface(player: player).allowsHitTesting(false)
            }
            VStack {
                Spacer()
                if state.phase == .preparing {
                    ProgressView().tint(.white).padding(16).background(.black.opacity(0.4), in: Circle())
                } else {
                    Button {
                        if state.phase == .playing { playback.pause() }
                        else { Task { await playback.play(media) } }
                    } label: {
                        if [.poster, .paused].contains(state.phase) {
                            Image("NexleapVideoPlay1029").resizable().frame(width: 44, height: 44)
                        } else {
                            Image(systemName: state.phase == .playing ? "pause.fill" : "arrow.counterclockwise")
                                .font(.system(size: 20, weight: .medium)).foregroundStyle(.white)
                                .frame(width: 44, height: 44).background(.black.opacity(0.45), in: Circle())
                        }
                    }.buttonStyle(.plain).disabled(state.phase == .unavailable)
                        .accessibilityLabel(zh ? (state.phase == .playing ? "暂停视频" : "播放视频") : (state.phase == .playing ? "Pause video" : "Play video"))
                        .accessibilityIdentifier(state.phase == .playing ? "demo.video.pause" : "demo.video.play")
                }
                Spacer()
                if state.phase == .failed || state.phase == .unavailable {
                    Text(zh ? "暂时无法播放，请重试" : "Couldn’t play. Try again.").font(.system(size: 12)).foregroundStyle(.white)
                        .padding(8).background(.black.opacity(0.5), in: Capsule())
                }
                VStack(spacing: 0) {
                    HStack {
                        Text(InlineMemoryVideo.timeLabel(state.position) + " / " + (state.duration.map(InlineMemoryVideo.timeLabel) ?? "–:––"))
                            .font(.system(size: 12, weight: .medium)).monospacedDigit().accessibilityIdentifier("demo.video.time")
                        Spacer()
                        if measuredAudio != false {
                            Button {
                                playback.toggleMute(media.id); muted?.wrappedValue = playback.state(for: media.id).muted
                            } label: { Image(systemName: state.muted ? "speaker.slash" : "speaker.wave.2").frame(width: 44, height: 44) }
                                .buttonStyle(.plain).accessibilityLabel(zh ? "切换原声" : "Toggle audio")
                        } else { Text(zh ? "无原声" : "No audio").font(.system(size: 11)) }
                    }.foregroundStyle(.white).shadow(color: .black, radius: 2)
                    Slider(value: Binding(get: { state.fraction }, set: { playback.updateSeek($0, for: media.id) }), in: 0...1) { editing in
                        if editing { playback.beginSeek(media.id) }
                        else { Task { await playback.finishSeek(media.id) } }
                    }.tint(.white).disabled(state.duration == nil).accessibilityLabel(zh ? "视频进度" : "Video position")
                        .accessibilityIdentifier("demo.video.seek")
                }.padding(.horizontal, 14).padding(.bottom, 16)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
            }
        }.clipped().contentShape(Rectangle())
            .task(id: url) {
                playback.setVisibility(1, for: media.id)
                if state.muted != (muted?.wrappedValue ?? initialMuted) { playback.toggleMute(media.id) }
                guard let asset = try? LocalVideoAsset.make(url), let duration = try? await asset.load(.duration).seconds else { playback.markUnavailable(media.id); return }
                measuredAudio = (try? await asset.loadTracks(withMediaType: .audio).isEmpty) == false
                guard !Task.isCancelled else { return }
                playback.recordMeasuredDuration(duration, for: media.id)
            }
            .onDisappear { playback.leavePage() }
            // The URL task can begin after the opening animation updates pageActive.
            // Read visibility through a single current-value lifecycle observer instead
            // of letting that task restore its captured pre-expansion inactive value.
            .onChange(of: pageActive && scenePhase == .active, initial: true) { _, active in playback.setPageActive(active) }
            .onChange(of: muted?.wrappedValue) { _, value in if let value, value != state.muted { playback.toggleMute(media.id) } }
    }
}

enum DemoExportError: Error { case missingMedia, unsupported, failed, photoPermissionDenied }
@MainActor enum DemoExportService {
    /// Keeps the full source aspect ratio and original bytes whenever no transformation
    /// is requested. Preview's 3:4 crop never silently becomes an export crop.
    static func export(_ media: DiaryMediaVM, muted: Bool = false) async throws -> URL {
        guard media.url.isFileURL, FileManager.default.isReadableFile(atPath: media.url.path) else { throw DemoExportError.missingMedia }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NexleapDemoShares", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let photoWatermark = media.kind == .photo && UserDefaults.standard.bool(forKey: LocalPhotoWatermarkPreferences.enabledKey)
        let ext = photoWatermark ? "jpg" : (media.kind == .video && muted) ? "mp4" : media.url.pathExtension
        let output = folder.appendingPathComponent("Nexleap-one-" + UUID().uuidString + "." + ext)
        if photoWatermark {
            guard let photo = UIImage(contentsOfFile: media.url.path), let stamp = NexleapOneArtwork.white else { throw DemoExportError.missingMedia }
            let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
            let size = CGSize(width: photo.size.width * photo.scale, height: photo.size.height * photo.scale)
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                photo.draw(in: CGRect(origin: .zero, size: size))
                let width = size.width * 0.22, inset = size.width * 0.035
                let height = width * stamp.size.height / stamp.size.width
                // The native artwork has a real luminance-derived alpha channel.
                stamp.draw(in: CGRect(x: inset, y: size.height - height - inset, width: width, height: height))
            }
            guard let bytes = image.jpegData(compressionQuality: 0.95) else { throw DemoExportError.failed }
            try bytes.write(to: output, options: .atomic)
        } else if media.kind == .video && muted {
            let asset = try LocalVideoAsset.make(media.url)
            guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw DemoExportError.unsupported }
            let composition = AVMutableComposition()
            guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw DemoExportError.unsupported }
            let duration = try await asset.load(.duration)
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: video, at: .zero)
            track.preferredTransform = try await video.load(.preferredTransform)
            guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { throw DemoExportError.unsupported }
            exporter.outputURL = output; exporter.outputFileType = .mp4
            await exporter.export()
            guard exporter.status == .completed else { throw exporter.error ?? DemoExportError.failed }
        } else { try FileManager.default.copyItem(at: media.url, to: output) }
        return output
    }
    static func saveToPhotos(_ url: URL, kind: DiaryMediaKindVM) async throws {
        let current = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        let status = current == .notDetermined ? await PHPhotoLibrary.requestAuthorization(for: .addOnly) : current
        guard status == .authorized || status == .limited else { throw DemoExportError.photoPermissionDenied }
        try await PHPhotoLibrary.shared().performChanges {
            if kind == .video { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) }
            else { PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url) }
        }
    }
}
