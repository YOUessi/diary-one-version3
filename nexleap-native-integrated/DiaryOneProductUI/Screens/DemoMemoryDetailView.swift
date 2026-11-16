import SwiftUI

/// Shared native Chapter presentation. Fixtures have separate note/feedback IDs;
/// service content uses the injected repository and never inherits demo artwork.
struct DemoMemoryDetailView: View {
    let detail: MemoryDetailVM
    let noteStore: any UserStoryStore
    var onStoryChanged: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.demoLibrary) private var library
    @State private var note: UserStorySnapshot?
    @State private var noteFailed = false
    @State private var editor: UserStoryEditorModel?
    @State private var share: DemoShareRequest?
    @State private var showingFeedback = false
    @State private var playback = InlinePlaybackController()
    @State private var loops = ChapterLoopCoordinator()
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    private var active: Bool { editor == nil && share == nil && !showingFeedback && scenePhase == .active }
    private var manualPlaying: Bool {
        guard let id = playback.activeMediaID else { return false }
        return [.playing, .preparing, .seeking].contains(playback.state(for: id).phase)
    }
    private func copy(_ text: String) -> String { detail.isDemo ? DemoCopy.text(text, locale: locale) : text }
    private var dateLabel: String {
        // Display dates can move in the curated demo while the persisted note
        // reference remains stable. Never expose that storage date as the label.
        guard let date = DiaryReadingPosition.date(for: detail.dateLabel)
            ?? DiaryReadingPosition.date(for: detail.reference.dayID) else { return detail.dateLabel }
        let formatter = DateFormatter()
        formatter.locale = locale; formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.setLocalizedDateFormatFromTemplate("yMMMd")
        return formatter.string(from: date)
    }
    private var feedbackStore: any ChapterFeedbackStore {
        if let library, detail.isDemo { return library.feedback }
        return FileChapterFeedbackStore(root: URL.applicationSupportDirectory.appendingPathComponent("NexleapLocalChapterFeedback"))
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .bottom) {
                        if let url = detail.heroLoopURL {
                            DemoLoopingClip(url: url, viewport: viewport.frame(in: .global), pageActive: active,
                                            showsLiveBadge: false, posterURL: detail.heroMedia?.url)
                        } else { LocalMediaThumbnail(media: detail.heroMedia) }
                        VStack {
                            // Retain the system's light/dark status-bar behavior.
                            // Contrast is supplied by a local translucent scrim;
                            // the full-bleed image keeps its frame and position.
                            let safeAreaHeight = max(20, viewport.safeAreaInsets.top)
                            let fadeHeight: CGFloat = 24
                            let tint: Color = colorScheme == .dark ? .black.opacity(0.56) : .white.opacity(0.82)
                            LinearGradient(stops: [
                                .init(color: tint, location: 0),
                                .init(color: tint, location: safeAreaHeight / (safeAreaHeight + fadeHeight)),
                                .init(color: .clear, location: 1)
                            ], startPoint: .top, endPoint: .bottom)
                            .frame(height: safeAreaHeight + fadeHeight)
                            Spacer(minLength: 0)
                        }.allowsHitTesting(false)
                        LinearGradient(colors: [.clear, Color.d1BackgroundBase], startPoint: .top, endPoint: .bottom)
                            .frame(height: 100).allowsHitTesting(false)
                    }
                    .frame(height: viewport.size.width * 284 / 393)
                    .overlay(alignment: .bottomTrailing) {
                        DemoMediaWatermark(width: 86).opacity(0.86).padding(.trailing, 12).padding(.bottom, 78)
                    }
                    .clipped()
                    VStack(alignment: .leading, spacing: 26) {
                        introduction
                        noteEntry
                        LazyVStack(alignment: .leading, spacing: 24) {
                            ForEach(detail.media) { media in
                                material(media, viewport: viewport.frame(in: .global))
                            }
                        }
                    }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 36)
                }
            }
            .scrollIndicators(.hidden).ignoresSafeArea(edges: .top)
            .overlay(alignment: .top) { controls.padding(.top, 4) }
            .blur(radius: editor != nil || showingFeedback || share != nil ? 6 : 0)
            .allowsHitTesting(editor == nil && !showingFeedback && share == nil)
            .onPreferenceChange(MediaFramesPreferenceKey.self) { frames in
                let visible = viewport.frame(in: .global)
                for (id, frame) in frames {
                    let intersection = frame.intersection(visible)
                    playback.setVisibility(frame.height > 0 && !intersection.isNull ? intersection.height / frame.height : 0, for: id)
                }
                if let id = playback.activeMediaID, frames[id] == nil { playback.setVisibility(0, for: id) }
            }
        }
        .environment(\.chapterLoopCoordinator, loops)
        .d1ScreenBackground().toolbar(.hidden, for: .navigationBar, .tabBar)
        .sheet(item: $editor) { model in YourStoryEditor(model: model) { snapshot in note = snapshot; onStoryChanged() } }
        .sheet(item: $share) { DemoSharePanel(request: $0) }
        .sheet(isPresented: $showingFeedback) {
            ChapterFeedbackSheet(reference: detail.reference, store: feedbackStore, language: zh ? .simplifiedChinese : .english)
        }
        .task(id: detail.reference) { await loadNote() }
        .onAppear {
            playback.setPageActive(active); loops.suspended = manualPlaying
        }
        .onChange(of: active) { _, value in playback.setPageActive(value) }
        .onChange(of: manualPlaying) { _, value in loops.suspended = value }
        .onDisappear { playback.leavePage(); loops.suspended = true }
    }
    @ViewBuilder private func material(_ media: MemoryMediaVM, viewport: CGRect) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if media.presentationKind == .live, let url = media.url {
                DemoLoopingClip(url: url, viewport: viewport, pageActive: active, posterURL: media.posterURL,
                                focusTimeMS: media.focusTimeMS, mediaID: media.id)
                    .aspectRatio(media.aspectRatio ?? 3 / 4, contentMode: .fit)
                    .overlay(alignment: .topTrailing) { action(media).padding(6) }
                    .overlay(alignment: .bottomLeading) { DemoMediaWatermark(width: 78).opacity(0.86).padding(12) }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else if media.kind == .originalVideo {
                InlineMemoryVideo(media: media, controller: playback, onShare: { openShare(media) })
            } else {
                LocalMediaThumbnail(media: media.diaryMedia, unavailableLabel: zh ? "图片暂不可用" : "Photo unavailable")
                    .aspectRatio(3 / 4, contentMode: .fit)
                    .overlay(alignment: .topTrailing) { action(media).padding(6) }
                    .overlay(alignment: .bottomLeading) { DemoMediaWatermark(width: 78).opacity(0.86).padding(12) }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            Text(caption(media)).font(.d1Caption).foregroundStyle(Color.d1TextSecondary).lineSpacing(4)
        }
    }
    private func action(_ media: MemoryMediaVM) -> some View {
        ChapterMaterialActionButton { openShare(media) }.accessibilityIdentifier("demo.media.share." + media.id)
            .disabled(media.diaryMedia == nil)
    }
    private func openShare(_ media: MemoryMediaVM) {
        guard let item = media.diaryMedia else { return }
        playback.pause()
        share = .init(title: copy(detail.title), text: "", media: item)
    }
    private func caption(_ media: MemoryMediaVM) -> String {
        let type = media.presentationKind == .live ? "Live" : media.kind == .photo ? (zh ? "照片" : "Photo") : (zh ? "视频" : "Video")
        let duration = media.durationSeconds.map { "\(Int($0))\(zh ? " 秒" : "s")" }
        return [type, duration, media.captureLabel.map(copy)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private var controls: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.white).frame(width: 32, height: 32).background(.black.opacity(0.72), in: Circle()).frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(zh ? "返回" : "Back").accessibilityIdentifier("demo.detail.back")
            Spacer()
            if library != nil {
                DemoStarButton(id: detail.reference.chapterID, overPhoto: true, visualSize: 32, backgroundOpacity: 0.72)
            }
        }.padding(.horizontal, 12)
    }
    private var introduction: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(copy(detail.title)).font(.d1ChapterTitle).tracking(-0.4)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("detail.title")
            Text([dateLabel, detail.timeLabel.map(copy)].compactMap { $0 }.joined(separator: " · "))
                .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(detail.tags, id: \.self) { MemoryTag(label: copy($0), tone: .primary) } }
            }
            HStack(alignment: .top, spacing: 8) {
                Text(copy(detail.aiStory)).font(.d1Body).foregroundStyle(Color.d1TextSecondary).lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 10).accessibilityIdentifier("detail.aiStory")
                Button { showingFeedback = true } label: {
                    Image(systemName: "exclamationmark.circle").font(.system(size: 17)).foregroundStyle(Color.d1TextSecondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(zh ? "反馈描述问题" : "Report an issue with this story")
                    .accessibilityIdentifier("chapter.feedback")
            }
        }
    }
    @ViewBuilder private var noteEntry: some View {
        if let note {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(zh ? "我的补记" : "My story").font(.d1SectionTitle)
                    Spacer()
                    Button { editor = UserStoryEditorModel(reference: detail.reference, snapshot: note, store: noteStore) } label: {
                        Text(note.text == nil ? (zh ? "添加" : "Add") : (zh ? "编辑" : "Edit"))
                            .font(.d1Caption).foregroundStyle(Color.d1TextSecondary).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier(note.text == nil ? "note.add" : "note.edit")
                }
                if let text = note.text { CollapsibleStoryText(text: text, language: zh ? .simplifiedChinese : .english) }
                else { Text(zh ? "写下当时的人、细节，或这一刻对我的意义。" : "A person, a detail, or what this moment meant to me.").font(.d1Caption).foregroundStyle(Color.d1TextSecondary) }
            }
        } else if noteFailed {
            Button(zh ? "补记读取失败，点击重试" : "Couldn’t load my story. Try again.") { Task { await loadNote() } }.font(.d1Caption)
        }
    }
    private func loadNote() async {
        do { note = try await noteStore.load(for: detail.reference); noteFailed = false }
        catch { noteFailed = true }
    }
}

struct DemoMediaWatermark: View {
    var width: CGFloat = 92
    var body: some View { NexleapOneMark(width: width, overPhoto: true).shadow(color: .black.opacity(0.45), radius: 2, y: 1).accessibilityHidden(true).allowsHitTesting(false) }
}

struct DemoViewerSelection: Identifiable {
    let id = UUID()
    let media: DiaryMediaVM
    let title: String
}
struct DemoMediaViewer: View {
    let selection: DemoViewerSelection
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var share: DemoShareRequest?
    var body: some View {
        GeometryReader { viewport in
            VStack(spacing: 16) {
                HStack {
                    Button { dismiss() } label: { Image(systemName:"xmark").frame(width:44,height:44) }.accessibilityLabel("Close").accessibilityIdentifier("demo.viewer.close")
                    Spacer()
                    Button { share = .init(title: selection.title, text: "", media: selection.media) } label: { Image(systemName:"square.and.arrow.up").frame(width:44,height:44) }.accessibilityLabel("Share").accessibilityIdentifier("demo.viewer.share")
                }.buttonStyle(.plain)
                Spacer(minLength:0)
                Group {
                    if selection.media.kind == .video { DemoVideoPlayer(url:selection.media.url, pageActive:share == nil) }
                    else { LocalMediaThumbnail(media:selection.media) }
                }
                .frame(height: DemoLayoutMetrics.viewerHeight(viewport.size))
                .overlay(alignment:.bottomTrailing) { DemoMediaWatermark().padding(12) }
                .clipShape(RoundedRectangle(cornerRadius:14))
                Text(selection.title).font(.d1Caption).lineLimit(2)
                Spacer(minLength:0)
            }.padding(.horizontal,16).foregroundStyle(.white)
        }.background(.black).sheet(item:$share) { DemoSharePanel(request:$0) }
    }
}
