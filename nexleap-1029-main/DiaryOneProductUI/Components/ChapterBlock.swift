import SwiftUI

struct ChapterBlock: View {
    let model: ChapterSummaryVM

    var body: some View {
        VStack(alignment: .leading, spacing: D1Spacing.content) {
            ChapterHero(model: model)
                .frame(height: 198)
                .clipShape(RoundedRectangle(cornerRadius: D1Radius.media, style: .continuous))
                .accessibilityLabel("Representative chapter image")

            VStack(alignment: .leading, spacing: D1Spacing.compact) {
                if let timeLabel = model.timeLabel {
                    Text(timeLabel)
                        .font(.d1Metadata)
                        .tracking(0.1)
                        .foregroundStyle(Color.d1TextTertiary)
                }

                Text(model.title)
                    .font(.d1ChapterTitle)
                    .foregroundStyle(Color.d1TextPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: D1Spacing.compact) {
                    ForEach(Array(model.tags.prefix(2)), id: \.self) { tag in
                        MemoryTag(label: tag, tone: .primary)
                    }
                }

                Text(model.story)
                    .font(.d1Body)
                    .foregroundStyle(Color.d1TextSecondary)
                    .lineSpacing(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
    }
}

private struct ChapterHero: View {
    let model: ChapterSummaryVM

    var body: some View {
        ZStack {
            if model.reference == nil, model.heroMedia == nil {
                FixtureChapterHero()
            } else {
                LocalMediaThumbnail(media: model.heroMedia)
            }
        }
        .clipped()
        .accessibilityLabel(model.heroMedia == nil ? "Representative chapter image" : "Chapter media")
    }
}

private struct FixtureChapterHero: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.d1BackgroundSubtle

                Image("D1ChapterEllipse")
                    .resizable()
                    .frame(width: proxy.size.width + 68, height: 150)
                    .position(x: proxy.size.width / 2, y: 193)

                Image("D1ChapterCircle")
                    .resizable()
                    .frame(width: 46, height: 46)
                    .position(x: max(23, proxy.size.width - 72), y: 53)
            }
        }
    }
}
