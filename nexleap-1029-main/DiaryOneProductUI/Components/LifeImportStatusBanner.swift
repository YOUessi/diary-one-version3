import SwiftUI

/// A compact inline status, not a modal and never an unlabeled spinning overlay.
struct LifeImportStatusBanner: View {
    let status: LifeImportStatus
    var onOpenDetails: (() -> Void)?
    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .subheadline) private var titleSize: CGFloat = 14
    @ScaledMetric(relativeTo: .caption) private var detailSize: CGFloat = 12

    private var language: D1AppLanguage {
        locale.language.languageCode?.identifier == "zh" ? .simplifiedChinese : .english
    }

    var body: some View {
        Group {
            if let onOpenDetails {
                Button(action: onOpenDetails) { content }
                    .buttonStyle(.plain)
                    .accessibilityHint(language.text("Open local import details", "打开本机导入详情"))
            } else {
                content
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("life.import.status")
    }

    private var content: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: status.symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 24, height: 24)
                .foregroundStyle(Color.d1TextSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(status.title(in: language))
                    .font(.system(size: titleSize, weight: .medium))
                    .foregroundStyle(Color.d1TextPrimary)
                Text(status.detail(in: language, hasDetailsAction: onOpenDetails != nil))
                    .font(.system(size: detailSize))
                    .foregroundStyle(Color.d1TextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let fraction = status.progressFraction {
                    ProgressView(value: fraction)
                        .tint(Color.d1TextSecondary)
                        .accessibilityLabel(language.text("Local import progress", "本机导入进度"))
                        .padding(.top, 3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if onOpenDetails != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.d1TextTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(minHeight: 68)
        .background(Color.d1BackgroundElevated)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
