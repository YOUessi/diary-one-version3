import SwiftUI

struct DemoMemoryCollection: View {
    let library: DemoLibrarySession
    let onOpenChapter: (MemoryReference) -> Void
    var onOpenMedia: (NexleapMediaSelection) -> Void = { _ in }
    @Environment(\.locale) private var locale
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            CapturedPreviewSection(items: CapturedByYouSummary(items: library.catalog.capturedByYou).items, onOpen: onOpenMedia)
            LifestyleAtlasSection(series: DemoLifestyleFixtures.series(catalog: library.catalog, locale: locale), onOpenChapter: onOpenChapter)
            VStack(alignment: .leading, spacing: 8) {
                Label(zh ? "我的收藏" : "Starred", systemImage: "star").font(.d1BodyEmphasis)
                let starred = library.catalog.chapters.filter { library.starredIDs.contains($0.id) }
                if starred.isEmpty {
                    Text(zh ? "喜欢的回忆，可以点星号留在这里。" : "Star a memory to keep it close.")
                        .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                }
                ForEach(starred) { chapter in
                    Button { onOpenChapter(chapter.reference) } label: {
                        HStack(spacing: 12) {
                            LocalMediaThumbnail(media: library.catalog.hero(chapter)).frame(width: 48, height: 64).clipShape(RoundedRectangle(cornerRadius: 6))
                            Text(DemoCopy.text(chapter.title, locale: locale)).font(.d1Body).lineLimit(2)
                            Spacer(); Image(systemName: "chevron.right").font(.system(size: 11))
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("demo.starred." + chapter.id)
                }
            }.padding(.top, 8).accessibilityIdentifier("memory.starred")
        }
    }
}
extension NexleapDemoCatalog.Original: Identifiable {}
extension NexleapDemoCatalog.Chapter: Identifiable {}

struct DemoDaySharePicker: View {
    let day: DiaryDayVM
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var share: DemoShareRequest?
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack { Text(zh ? "分享这一天的片刻" : "Share a moment").font(.d1ChapterTitle); Spacer(); Button { dismiss() } label: { Image(systemName:"xmark").frame(width:44,height:44) }.buttonStyle(.plain).accessibilityLabel("Close") }
                Text(zh ? "选择一段回忆。" : "Choose a memory cover.").font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                ForEach(day.items) { item in
                    switch item {
                    case .chapter(let chapter):
                        if let media=chapter.heroMedia { row(title:chapter.title,text:chapter.story,media:media) }
                    case .smallMemory:
                        EmptyView()
                    }
                }
            }.padding(20)
        }.background(Color.d1BackgroundElevated).presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
            .sheet(item:$share) { DemoSharePanel(request:$0) }
    }
    private func row(title:String,text:String,media:DiaryMediaVM) -> some View {
        Button { share = .init(title:DemoCopy.text(title,locale:locale),text:DemoCopy.text(text,locale:locale),media:media) } label: {
            HStack(spacing:12) { LocalMediaThumbnail(media:media).frame(width:54,height:70).clipShape(RoundedRectangle(cornerRadius:8)); Text(DemoCopy.text(title == "Aha" ? text : title,locale:locale)).font(.d1Body).lineLimit(2); Spacer(); Image(systemName:"chevron.right").font(.caption) }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
