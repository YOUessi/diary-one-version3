import SwiftUI

/// A compact inline status, not a modal and never an unlabeled spinning overlay.
struct V4ImportStatusBanner: View {
    let status: LifeImportStatus
    var onOpenDetails: (() -> Void)?
    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .subheadline) private var titleSize: CGFloat = 14
    @ScaledMetric(relativeTo: .caption) private var detailSize: CGFloat = 12

    private var language: D1AppLanguage {
        locale.language.languageCode?.identifier == "zh" ? .simplifiedChinese : .english
    }

    // Copy-only variant for the explicitly approved local-import screen.
    private var cloudImportDetail: String {
        switch status {
        case .importing(let completed, let total):
            language.text("Copying selected media to this iPhone · \(completed) / \(total)", "正在将所选素材保存到本机 · \(completed) / \(total)")
        case .imported(let count, let duplicates):
            count == 0 && duplicates > 0
                ? language.text("Duplicates skipped · No new material uploaded", "重复素材已跳过 · 未上传新增素材")
                : language.text("Saved locally · Cloud processing follows; check Life for job status", "已保存到本机 · 将进行云端处理，任务状态请查看首页")
        case .stored:
            language.text("Saved locally · Check Life for generation status", "素材已保存到本机 · 生成状态请查看首页")
        case .failed, .cancelled:
            status.detail(in: language, hasDetailsAction: onOpenDetails != nil)
        }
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
                Text(cloudImportDetail)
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
