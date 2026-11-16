import SwiftUI

struct MemoryHomeView: View {
    let capturedByYou: [CapturedItemVM]
    let lifestyleSeries: [LifestyleSeriesVM]
    let onSearch: () -> Void
    var onOpenChapter: (MemoryReference) -> Void = { _ in }
    @Environment(\.locale) private var locale
    @Environment(\.demoLibrary) private var demoLibrary
    @State private var selectedMedia: NexleapMediaSelection?
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    private var captures: [CapturedItemVM] { CapturedByYouSummary(items: capturedByYou).items }

    var body: some View {
        GeometryReader { viewport in
            ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 30) {
                        Text(zh ? "记忆" : "Memory").font(.d1LargeTitle).accessibilityIdentifier("screen.memory.title")
                        Button(action: onSearch) {
                            HStack(spacing: 10) {
                                Image(systemName: "magnifyingglass").font(.system(size: 20)).frame(width: 22, height: 22).accessibilityHidden(true)
                                Text(zh ? "寻找我的记忆" : "Find your memories").font(.system(size: 16))
                                Spacer(minLength: 0)
                            }.foregroundStyle(Color.d1TextSecondary).padding(.horizontal, 14).frame(height: 48)
                                .background(Color.d1BackgroundElevated, in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain).accessibilityIdentifier("memory.search.open")
                        if let demoLibrary {
                            DemoMemoryCollection(library: demoLibrary, onOpenChapter: onOpenChapter,
                                                 onOpenMedia: { selectedMedia = $0 })
                        } else {
                            CapturedPreviewSection(items: captures, onOpen: { selectedMedia = $0 })
                            LifestyleAtlasSection(series: lifestyleSeries.filter(\.hasTraceableEvidence), onOpenChapter: onOpenChapter)
                        }
                        Color.clear.frame(height: 20)
                    }.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 24)
                }.scrollIndicators(.hidden)
                    .d1BackdropBlur(active: selectedMedia != nil)
                    .allowsHitTesting(selectedMedia == nil).accessibilityHidden(selectedMedia != nil)
                if let selectedMedia {
                    NexleapMediaOverlay(selection: selectedMedia, viewport: viewport.frame(in: .global)) { self.selectedMedia = nil }
                }
            }
        }
        .d1ScreenBackground().accessibilityIdentifier(D1AccessibilityID.memoryScreen)
        .preference(key: D1HidesTabBarPreference.self, value: selectedMedia != nil)
    }
}

struct CapturedPreviewSection: View {
    let items: [CapturedItemVM]
    let onOpen: (NexleapMediaSelection) -> Void
    @Environment(\.locale) private var locale
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(zh ? "由我记录" : "Captured by me").font(.d1SectionTitle)
                Spacer()
                if !items.isEmpty {
                    NavigationLink(value: MemoryRoute.captured(items)) {
                        HStack(spacing: 4) { Text(zh ? "查看全部" : "See all"); Image(systemName: "chevron.right").font(.system(size: 9)) }
                            .font(.d1Caption).foregroundStyle(Color.d1TextSecondary).frame(minHeight: 44)
                    }.buttonStyle(.plain).accessibilityIdentifier("demo.gallery.open")
                }
            }
            Text(zh ? "只属于我主动拍下的片刻。" : "Only moments I captured manually.")
                .font(.d1Description).foregroundStyle(Color.d1TextSecondary)
            if items.isEmpty {
                Text(zh ? "还没有手动拍摄的素材。" : "No manual captures yet.")
                    .font(.d1Body).foregroundStyle(Color.d1TextSecondary).padding(.vertical, 12)
            } else {
                HStack(spacing: 10) {
                    ForEach(Array(items.prefix(3))) { item in
                        CapturedMediaTile(item: item, onOpen: onOpen).aspectRatio(3.0/4.0, contentMode: .fit)
                    }
                }
                let photos = items.filter { $0.mediaKind == .photo }.count
                let videos = items.filter { $0.mediaKind == .video }.count
                Text(zh ? "\(photos) 张照片 · \(videos) 段视频" : "\(photos) photos · \(videos) videos")
                    .font(.d1Caption).foregroundStyle(Color.d1TextSecondary).accessibilityIdentifier("demo.gallery.count")
            }
        }
    }
}

struct CapturedMediaTile: View {
    let item: CapturedItemVM
    let onOpen: (NexleapMediaSelection) -> Void
    @State private var source = CGRect.zero
    var body: some View {
        Button {
            if let media = item.media { onOpen(.init(media: media, title: item.accessibilityLabel, source: source, poster: item.poster)) }
        } label: {
            LocalMediaThumbnail(media: item.poster ?? item.media)
                .overlay(alignment: .bottomTrailing) {
                    if item.mediaKind == .video {
                        Image(systemName: "play.fill").font(.system(size: 10)).foregroundStyle(.white)
                            .padding(7).background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 5)).padding(6)
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(item.media == nil)
            .accessibilityLabel(item.accessibilityLabel).accessibilityIdentifier("demo.original." + item.id)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { source = $0 }
    }
}

struct NexleapCapturedGallery: View {
    let items: [CapturedItemVM]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var filter = 0
    @State private var selected: NexleapMediaSelection?
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    private var shown: [CapturedItemVM] { items.filter { filter == 0 || (filter == 1 ? $0.mediaKind == .photo : $0.mediaKind == .video) } }
    var body: some View {
        GeometryReader { viewport in
            ZStack {
                VStack(spacing: 0) {
                    NexleapBackHeader(title: zh ? "由我记录" : "Captured by me")
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            Picker(zh ? "素材类型" : "Media type", selection: $filter) {
                                Text(zh ? "全部" : "All").tag(0); Text(zh ? "照片" : "Photos").tag(1); Text(zh ? "视频" : "Videos").tag(2)
                            }.pickerStyle(.segmented).accessibilityIdentifier("captured.filter")
                            if shown.isEmpty {
                                Text(zh ? "这个分类还没有素材。" : "No captures in this category yet.")
                                    .font(.d1Body).foregroundStyle(Color.d1TextSecondary).padding(.vertical, 24)
                            }
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                                ForEach(shown) { item in CapturedMediaTile(item: item) { selected = $0 }.aspectRatio(3.0/4.0, contentMode: .fit) }
                            }
                        }.padding(20)
                    }.scrollIndicators(.hidden)
                }.d1BackdropBlur(active: selected != nil).allowsHitTesting(selected == nil).accessibilityHidden(selected != nil)
                if let selected { NexleapMediaOverlay(selection: selected, viewport: viewport.frame(in: .global)) { self.selected = nil } }
            }
        }.d1ScreenBackground().toolbar(.hidden, for: .navigationBar)
            .preference(key: D1HidesTabBarPreference.self, value: true)
    }
}

struct NexleapBackHeader: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    var body: some View {
        HStack(spacing: 0) {
            Button { dismiss() } label: { Image(systemName: "chevron.left").font(.system(size: 20)).frame(width: 44, height: 44) }
                .buttonStyle(.plain).accessibilityLabel(locale.language.languageCode?.identifier == "zh" ? "返回" : "Back").accessibilityIdentifier("section.back")
            Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 0)
        }.padding(.horizontal, 12).frame(minHeight: 44)
    }
}
