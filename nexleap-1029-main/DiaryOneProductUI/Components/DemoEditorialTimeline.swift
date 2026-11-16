import SwiftUI

/// Service order is authoritative. This layout never sorts, caps or pads chapters.
/// Suspended Aha data is retained in storage but has no active 1029 route.
struct DemoEditorialTimeline: View {
    let day: DiaryDayVM
    var playbackViewport: CGRect = .zero
    var pageActive = false
    var onAha: (SmallMemoryVM, CGRect) -> Void = { _, _ in }
    var onRecap: (DailyRecapVM, CGRect) -> Void = { _, _ in }
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    private var chapters: [ChapterSummaryVM] {
        day.items.compactMap { if case let .chapter(chapter) = $0 { return chapter }; return nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let recap = day.recap {
                timelineRow(time: zh ? "一天结束" : "Day end", place: zh ? "回顾" : "Recap") {
                    TimelineRecapCard(recap: recap, onOpen: onRecap)
                }
            }
            ForEach(chapters) { chapter in
                timelineRow(time: chapter.timeLabel.map { DemoCopy.text($0, locale: locale) } ?? "—",
                            place: chapter.locationLabel.map { DemoCopy.text($0, locale: locale) },
                            tags: chapter.tags.map { DemoCopy.text($0, locale: locale) }) {
                    VStack(alignment: .leading, spacing: 12) {
                        DemoChapterCard(chapter: chapter, playbackViewport: playbackViewport, pageActive: pageActive)
                            .aspectRatio(3.0 / 4.0, contentMode: .fit)
                        Text(DemoCopy.text(chapter.previewText ?? chapter.story, locale: locale))
                            .font(.d1Body).lineSpacing(6)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @ViewBuilder private func timelineRow<Content: View>(time: String, place: String?, tags: [String] = [], @ViewBuilder content: () -> Content) -> some View {
        if typeSize >= .xxLarge {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(time).font(.d1Timeline).foregroundStyle(Color.d1AccentFill)
                }
                metadata(tags: tags, place: place)
                content()
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                TimelineMetadataGutter {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(time).font(.d1Timeline).foregroundStyle(Color.d1AccentFill)
                        metadata(tags: tags, place: place)
                    }
                }
                content().frame(maxWidth: .infinity, alignment: .leading)
            }.fixedSize(horizontal: false, vertical: true)
        }
    }

    private func metadata(tags: [String], place: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !tags.isEmpty {
                Text(tags.joined(separator: " · "))
                    .font(.system(size: 12)).lineSpacing(3)
            }
            if let place, !place.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(alignment: .top, spacing: 3) {
                    if !tags.isEmpty { Image(systemName: "mappin").font(.system(size: 11)).padding(.top, 2).accessibilityHidden(true) }
                    Text(place).font(.system(size: 11)).lineSpacing(3)
                }
            }
        }.foregroundStyle(Color.d1TextSecondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// The guide begins after the actual wrapped metadata, never through a tag or place.
private struct TimelineMetadataGutter<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var metadataHeight: CGFloat = 0
    var body: some View {
        content().frame(width: 68, alignment: .leading).padding(.top, 2)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { metadataHeight = $0 }
            .frame(maxHeight: .infinity, alignment: .top)
            .background {
                GeometryReader { geometry in
                    Path { path in
                        let start = metadataHeight + 16
                        if start < geometry.size.height - 4 {
                            path.move(to: CGPoint(x: 1, y: start))
                            path.addLine(to: CGPoint(x: 1, y: geometry.size.height - 4))
                        }
                    }.stroke(Color.d1TextSecondary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                }
            }
    }
}

struct DemoChapterCard: View {
    let chapter: ChapterSummaryVM
    var playbackViewport: CGRect = .zero
    var pageActive = false
    var narrow = false
    @Environment(\.locale) private var locale
    var body: some View {
        Group {
            if let reference = chapter.reference {
                NavigationLink(value: reference) { cover }.buttonStyle(.plain)
            } else { cover }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityIdentifier("diary.chapter." + chapter.id)
    }
    private var cover: some View {
        ZStack(alignment: .bottomLeading) {
            if let url = chapter.heroLoopURL {
                DemoLoopingClip(url: url, viewport: playbackViewport, pageActive: pageActive,
                                showsLiveBadge: false, posterURL: chapter.heroMedia?.url)
                    .allowsHitTesting(false)
            } else { LocalMediaThumbnail(media: chapter.heroMedia) }
            LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: .black.opacity(0.72), location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 5) {
                Text(DemoCopy.text(chapter.title, locale: locale)).font(.d1CoverTitle)
                    .tracking(-0.1).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }.foregroundStyle(.white).padding(12)
        }.contentShape(Rectangle())
    }
}

private struct TimelineRecapCard: View {
    let recap: DailyRecapVM
    let onOpen: (DailyRecapVM, CGRect) -> Void
    @State private var source = CGRect.zero
    @Environment(\.locale) private var locale
    var body: some View {
        Button { onOpen(recap, source) } label: {
            ZStack(alignment: .bottomLeading) {
                LocalMediaThumbnail(media: recap.poster ?? recap.media)
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(locale.language.languageCode?.identifier == "zh" ? "每日回顾" : "Daily recap").font(.d1CoverTitle)
                        Text("\(recap.chapterCount) " + (locale.language.languageCode?.identifier == "zh" ? "个篇章 · 30 秒" : "chapters · 30 sec")).font(.d1Caption)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(.black)
                        .frame(width: 44, height: 44).background(.white, in: Circle())
                }.foregroundStyle(.white).padding(12)
            }.aspectRatio(16.0 / 9.0, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).accessibilityIdentifier("life.recap." + recap.id)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { source = $0 }
    }
}

struct DemoStarButton: View {
    let id: String
    var overPhoto = false
    var visualSize: CGFloat = 36
    var backgroundOpacity: Double = 0.28
    @Environment(\.demoLibrary) private var library
    @Environment(\.locale) private var locale
    private var starred: Bool { library?.starredIDs.contains(id) == true }
    var body: some View {
        Button { library?.toggleStar(id) } label: {
            Image(systemName: starred ? "star.fill" : "star")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(overPhoto ? .white : Color.d1TextPrimary)
                .frame(width: visualSize, height: visualSize)
                .background(overPhoto ? .black.opacity(backgroundOpacity) : .clear, in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .disabled(library == nil || library?.storageError == true)
            .accessibilityLabel(locale.language.languageCode?.identifier == "zh" ? (starred ? "取消收藏" : "收藏") : (starred ? "Unstar memory" : "Star memory"))
            .accessibilityValue(starred ? "Starred" : "Not starred")
            .accessibilityIdentifier("demo.star." + id)
    }
}

struct DemoAhaCard: View {
    let aha: SmallMemoryVM
    var compact = false
    let onOpen: (SmallMemoryVM, CGRect) -> Void
    @State private var frame = CGRect.zero
    @Environment(\.locale) private var locale
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button { onOpen(aha, frame) } label: {
                ZStack {
                Color.clear
                if compact {
                    HStack(spacing: 0) {
                        LocalMediaThumbnail(media: aha.media).frame(width: 166, height: 166)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Aha").font(.caption.weight(.semibold))
                            Text(DemoCopy.text(aha.text, locale: locale)).font(.d1BodyEmphasis).lineLimit(4)
                            Text(aha.timeLabel ?? "").font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    GeometryReader { proxy in
                        VStack(alignment: .leading, spacing: 0) {
                            LocalMediaThumbnail(media: aha.media)
                                .frame(height: max(90, proxy.size.height - 76))
                                .overlay(alignment: .topLeading) {
                                    Text("Aha").font(.caption2.weight(.semibold)).foregroundStyle(.white)
                                        .padding(.horizontal, 8).padding(.vertical, 5)
                                        .background(.black.opacity(0.35), in: Capsule()).padding(10)
                                }
                            VStack(alignment: .leading, spacing: 5) {
                                Text(DemoCopy.text(aha.text, locale: locale)).font(.system(size: 13, weight: .medium)).lineLimit(2)
                                Text(aha.timeLabel ?? "").font(.system(size: 11)).foregroundStyle(Color.d1TextSecondary)
                            }.padding(10)
                        }
                    }
                }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("demo.aha." + aha.id)
            if !compact { DemoStarButton(id: aha.id, overPhoto: true).padding(3) }
        }
        .background(Color.d1BackgroundSubtle).clipShape(RoundedRectangle(cornerRadius: 16))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
    }
}

/// The thumbnail itself is deliberately noninteractive. Its owning button must
/// provide a rectangular hit surface, including empty/transparent image pixels.
struct DemoTappableThumbnail: View {
    let media: DiaryMediaVM?
    var body: some View {
        ZStack {
            Color.clear
            LocalMediaThumbnail(media: media)
        }.contentShape(Rectangle())
    }
}

struct DemoAhaSelection: Identifiable {
    let aha: SmallMemoryVM
    let source: CGRect
    var id: String { aha.id }
}

struct DemoAhaOverlay: View {
    let selection: DemoAhaSelection
    let viewport: CGRect
    let onClose: () -> Void
    @State private var expanded = false
    @State private var share: DemoShareRequest?
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let width = min(viewport.width - 36, 430)
        ZStack {
            Color.black.opacity(expanded ? 0.2 : 0).contentShape(Rectangle()).onTapGesture { close() }
            VStack(alignment: .leading, spacing: 0) {
                LocalMediaThumbnail(media: selection.aha.media).frame(height: width)
                    .overlay(alignment: .topTrailing) {
                        Button { close() } label: { Image(systemName: "xmark").font(.body).frame(width: 44, height: 44).background(.ultraThinMaterial,in:Circle()) }
                            .buttonStyle(.plain).padding(10).accessibilityLabel("Close").accessibilityIdentifier("demo.aha.close")
                    }
                VStack(alignment: .leading, spacing: 14) {
                    HStack { Text("Aha · " + (selection.aha.timeLabel ?? "")).font(.d1Caption).foregroundStyle(Color.d1TextSecondary); Spacer(); DemoStarButton(id: selection.id) }
                    Text(DemoCopy.text(selection.aha.text, locale: locale)).font(.d1ChapterTitle).fixedSize(horizontal:false, vertical:true)
                    if let media = selection.aha.media {
                        Button { share = .init(title: "Aha", text: DemoCopy.text(selection.aha.text, locale: locale), media: media) } label: {
                            Label(locale.language.languageCode?.identifier == "zh" ? "分享" : "Share", systemImage: "square.and.arrow.up")
                                .font(.d1Action).frame(minHeight: 44)
                        }.buttonStyle(.plain).accessibilityIdentifier("demo.aha.share")
                    }
                }.padding(20)
            }
            .frame(width: width).background(Color.d1BackgroundElevated).clipShape(RoundedRectangle(cornerRadius: 24))
            .scaleEffect(expanded || reduceMotion ? 1 : max(0.1, selection.source.width / width))
            .offset(x: expanded || reduceMotion ? 0 : selection.source.midX - viewport.midX,
                    y: expanded || reduceMotion ? 0 : selection.source.midY - viewport.midY)
            .opacity(expanded ? 1 : 0)
        }
        .onAppear { withAnimation(.easeOut(duration: reduceMotion ? 0.12 : 0.28)) { expanded = true } }
        .sheet(item: $share) { DemoSharePanel(request: $0) }
        .accessibilityAddTraits(.isModal)
    }
    private func close() {
        withAnimation(.easeIn(duration: reduceMotion ? 0.1 : 0.22)) { expanded = false }
        Task { try? await Task.sleep(for: .milliseconds(220)); onClose() }
    }
}
