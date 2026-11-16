import Foundation

/// Local transfer evidence only. There deliberately is no `processing` case:
/// a future backend adapter must provide a separately verified job state.
enum LifeImportStatus: Equatable, Sendable {
    case importing(completed: Int, total: Int)
    case imported(count: Int, duplicates: Int)
    case stored(count: Int)
    case failed
    case cancelled

    var progressFraction: Double? {
        guard case let .importing(completed, total) = self, total > 0 else { return nil }
        return min(1, max(0, Double(completed) / Double(total)))
    }

    var isImporting: Bool {
        if case .importing = self { return true }
        return false
    }

    var symbol: String {
        switch self {
        case .importing: "arrow.down"
        case .imported: "checkmark"
        case .stored: "tray"
        case .failed: "exclamationmark"
        case .cancelled: "minus"
        }
    }

    func title(in language: D1AppLanguage) -> String {
        switch self {
        case .importing: language.text("Importing media", "正在导入素材")
        case .imported(let count, let duplicates):
            count == 0 && duplicates > 0
                ? language.text("Already on this iPhone", "素材已在本机")
                : language.text("Saved to this iPhone", "素材已存入本机")
        case .stored: language.text("Media on this iPhone", "本机已有素材")
        case .failed: language.text("Import didn’t finish", "导入未完成")
        case .cancelled: language.text("Import cancelled", "导入已取消")
        }
    }

    /// Only actionable Life banners may invite a tap. The import sheet also
    /// reuses this status, but its result card has no navigation action.
    func detail(in language: D1AppLanguage, hasDetailsAction: Bool = false) -> String {
        switch self {
        case .importing(let completed, let total):
            total > 0
                ? language.text("\(completed) of \(total) items · Staying on this iPhone", "\(completed) / \(total) 项 · 仅保存到本机")
                : language.text("Reading your selection · Nothing is being uploaded", "正在读取所选素材 · 不会上传")
        case .imported(let count, let duplicates):
            count == 0 && duplicates > 0
                ? language.text("\(duplicates) duplicates skipped · Nothing uploaded", "已跳过 \(duplicates) 项重复素材 · 未上传")
                : language.text("\(count) new items · Memory generation is not connected", "新增 \(count) 项 · 记忆生成服务尚未接入")
        case .stored(let count):
            language.text("\(count) items · Memory generation is not connected", "\(count) 项素材 · 记忆生成服务尚未接入")
        case .failed:
            hasDetailsAction
                ? language.text("No partial selection was saved. Tap to try again.", "本次未保存部分素材，轻点重新选择。")
                : language.text("No partial selection was saved.", "本次未保存部分素材。")
        case .cancelled:
            hasDetailsAction
                ? language.text("No partial selection was saved. Tap for details.", "本次未保存部分素材，轻点查看详情。")
                : language.text("No partial selection was saved.", "本次未保存部分素材。")
        }
    }
}
