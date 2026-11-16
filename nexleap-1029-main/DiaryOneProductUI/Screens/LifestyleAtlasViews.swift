import SwiftUI

struct LifestyleAtlasSection: View {
    let series: [LifestyleSeriesVM]
    let onOpenChapter: (MemoryReference) -> Void
    @Environment(\.locale) private var locale
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(zh ? "我的生活方式" : "My lifestyle").font(.d1SectionTitle)
                Spacer()
                if !series.isEmpty {
                    NavigationLink(value: MemoryRoute.lifestyles(series)) {
                        Text(zh ? "查看全部" : "See all").font(.d1Caption).foregroundStyle(Color.d1TextSecondary).frame(minHeight: 44)
                    }.buttonStyle(.plain).accessibilityIdentifier("lifestyle.seeAll")
                }
            }
            Text(zh ? "总想再去做的那些事。" : "The things I return to.").font(.d1Description).foregroundStyle(Color.d1TextSecondary)
            if series.isEmpty {
                Text(zh ? "更多日子的记录，会慢慢呈现生活的样子。" : "Over time, my days will tell a larger story.")
                    .font(.d1Body).foregroundStyle(Color.d1TextSecondary).padding(.vertical, 16)
                    .accessibilityIdentifier("memory.lifestyle.empty")
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(series) { item in
                            NavigationLink(value: MemoryRoute.lifestyle(item)) {
                                LifestyleAtlasCover(series: item).frame(width: 158)
                            }.buttonStyle(.plain).accessibilityIdentifier("lifestyle.atlas." + item.id)
                        }
                    }.padding(.vertical, 2)
                }.scrollIndicators(.hidden)
            }
        }
    }
}

private struct LifestyleAtlasCover: View {
    let series: LifestyleSeriesVM
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LocalMediaThumbnail(media: series.cover ?? series.evidence.first?.cover)
                .frame(height: 120).clipShape(RoundedRectangle(cornerRadius: 4))
            Text(series.category ?? series.title).font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
            Text(series.title).font(.d1BodyEmphasis).lineLimit(2).frame(minHeight: 38, alignment: .topLeading)
        }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.d1BackgroundElevated, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.d1BorderSubtle, lineWidth: 0.7))
    }
}

struct LifestyleAtlasCollection: View {
    let series: [LifestyleSeriesVM]
    let onOpenChapter: (MemoryReference) -> Void
    @Environment(\.locale) private var locale
    var body: some View {
        VStack(spacing: 0) {
            NexleapBackHeader(title: locale.language.languageCode?.identifier == "zh" ? "我的生活方式" : "My lifestyle")
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 16) {
                    ForEach(series) { item in
                        NavigationLink(value: MemoryRoute.lifestyle(item)) { LifestyleAtlasCover(series: item) }.buttonStyle(.plain)
                    }
                }.padding(20)
            }.scrollIndicators(.hidden)
        }.d1ScreenBackground().toolbar(.hidden, for: .navigationBar).preference(key: D1HidesTabBarPreference.self, value: true)
    }
}

struct LifestyleSeriesDetailView: View {
    let series: LifestyleSeriesVM
    var onOpenChapter: (MemoryReference) -> Void = { _ in }
    @Environment(\.locale) private var locale
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }
    var body: some View {
        VStack(spacing: 0) {
            NexleapBackHeader(title: zh ? "我的生活方式" : "My lifestyle")
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    LocalMediaThumbnail(media: series.cover ?? series.evidence.first?.cover)
                        .frame(height: 218).clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(alignment: .bottomLeading) {
                            Text(series.category ?? series.title).font(.d1Caption).foregroundStyle(.white)
                                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.black.opacity(0.25))
                        }.clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 8) {
                        if let range = series.rangeLabel { Text(range).font(.d1Caption).foregroundStyle(Color.d1TextSecondary) }
                        Text(series.title).font(.system(size: 28, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                        Text(series.summary).font(.d1Body).lineSpacing(6).foregroundStyle(Color.d1TextSecondary)
                    }
                    if series.isIllustrative {
                        Text(zh ? "示例图鉴 · 以下统计用于展示，不是从这些片段推算的个人数据。" : "Sample atlas · These illustrative statistics are not inferred from the demo clips.")
                            .font(.d1Caption).foregroundStyle(Color.d1TextTertiary).accessibilityIdentifier("lifestyle.demo.notice")
                    }
                    if !series.metrics.isEmpty {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(series.metrics) { metric in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(metric.value).font(.system(size: 25, weight: .medium))
                                    Text(metric.label).font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                                }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                                    .accessibilityHint(metric.sourceLabel)
                            }
                        }.padding(.vertical, 16)
                    }
                    ForEach(series.observations) { observation in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(observation.title).font(.d1SectionTitle)
                            Text(observation.detail).font(.d1Body).lineSpacing(6).foregroundStyle(Color.d1TextSecondary)
                        }
                    }
                    Text(zh ? "相关回忆" : "Related memories").font(.d1SectionTitle)
                    ForEach(series.evidence) { item in
                        Group {
                            if let reference = item.reference {
                                NavigationLink(value: MemoryRoute.chapter(reference)) { evidenceRow(item) }.buttonStyle(.plain)
                                    .accessibilityIdentifier("lifestyle.evidence." + item.memoryID)
                            } else { evidenceRow(item) }
                        }
                    }
                }.padding(20).padding(.bottom, 24)
            }.scrollIndicators(.hidden)
        }.d1ScreenBackground().toolbar(.hidden, for: .navigationBar).preference(key: D1HidesTabBarPreference.self, value: true)
    }
    private func evidenceRow(_ item: LifestyleEvidenceVM) -> some View {
        HStack(spacing: 12) {
            LocalMediaThumbnail(media: item.cover ?? series.cover).frame(width: 64, height: 84).clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title).font(.d1BodyEmphasis).lineLimit(3)
                Text(item.dayID).font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
            }
            Spacer(minLength: 0)
            if item.reference != nil { Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Color.d1TextSecondary) }
        }.contentShape(Rectangle())
    }
}

/// Explicit design fixtures, not clustering or backend acceptance criteria.
enum DemoLifestyleFixtures {
    static func series(catalog: NexleapDemoCatalog, locale: Locale) -> [LifestyleSeriesVM] {
        let zh = locale.language.languageCode?.identifier == "zh"
        let examples: [(String, String, String, String, String, String)] = [
            ("citywalk", "Citywalk", "城市漫步", "The long way home", "总想绕远一点", "8"),
            ("hiking", "Hiking", "徒步", "Room to breathe", "走进开阔的地方", "6"),
            ("cycling", "Cycling", "骑行", "Another turn ahead", "下一个路口见", "7")
        ]
        return examples.compactMap { id, category, categoryZH, title, titleZH, count in
            guard let chapter = catalog.chapters.first(where: { $0.id == id }) else { return nil }
            return LifestyleSeriesVM(id: "sample-" + id, title: zh ? titleZH : title,
                summary: DemoCopy.text(chapter.story, locale: locale),
                evidence: [.init(memoryID: chapter.id, dayID: chapter.day, title: DemoCopy.text(chapter.title, locale: locale), reference: chapter.reference, cover: catalog.hero(chapter))],
                category: zh ? categoryZH : category, cover: catalog.hero(chapter),
                rangeLabel: zh ? "示例 · 六月—八月" : "Sample · June–August",
                metrics: [.init(id: "outings", value: count, label: zh ? "次出行（示例）" : "sample outings", sourceLabel: "Design fixture; not measured"),
                          .init(id: "places", value: "3", label: zh ? "处地点（示例）" : "sample places", sourceLabel: "Design fixture; not measured")],
                observations: [], isIllustrative: true)
        }
    }
}
