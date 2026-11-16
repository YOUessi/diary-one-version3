import Foundation

/// A saved phone-side mapping. A device adapter must separately report applied/failed.
enum NexleapCaptureMode: Int, CaseIterable, Identifiable, Sendable {
    case photo, video15, video30, longVideo
    var id: Int { rawValue }
    func moved(by steps: Int) -> Self {
        let count = Self.allCases.count
        return Self(rawValue: ((rawValue + steps % count) % count + count) % count)!
    }
    func title(in language: D1AppLanguage) -> String {
        switch self {
        case .photo: language.text("Photo", "拍照")
        case .video15: language.text("15-second video", "15 秒视频")
        case .video30: language.text("30-second video", "30 秒视频")
        case .longVideo: language.text("Long video", "长视频")
        }
    }
}

enum NexleapLongVideoDuration: Int, CaseIterable, Identifiable, Sendable {
    case twoMinutes = 120, fiveMinutes = 300
    var id: Int { rawValue }
    func title(in language: D1AppLanguage) -> String {
        language.text("\(rawValue / 60) min", "\(rawValue / 60) 分钟")
    }
}

enum NexleapDialPreferences {
    static let longVideoSecondsKey = "nexleap.device.localChoice.v1.longVideoSeconds"
    static let defaultLongVideoSeconds = NexleapLongVideoDuration.twoMinutes.rawValue
    static let degreesPerStep = 20
}

enum LocalPhotoWatermarkPreferences {
    static let enabledKey = "nexleap.export.localChoice.v1.photoWatermarkEnabled"
    // Local preview fallback only. The production default remains a product decision.
    static let previewDefault = false
}

struct NexleapStoragePlan: Identifiable, Equatable, Sendable {
    let id: String
    let capacityGB: Int
    let monthlyUSD: Int
    var capacityLabel: String { capacityGB == 1_000 ? "1 TB" : "\(capacityGB) GB" }
    static let catalog: [Self] = [
        .init(id: "free_60gb", capacityGB: 60, monthlyUSD: 0),
        .init(id: "monthly_500gb", capacityGB: 500, monthlyUSD: 5),
        .init(id: "monthly_1tb", capacityGB: 1_000, monthlyUSD: 8)
    ]
}

/// Display-only readings. Unknown is distinct from zero; backend/device owns capacity.
struct NexleapStorageReading: Equatable, Sendable {
    let usedGB: Double?
    let totalGB: Double?
    static let unknown = Self(usedGB: nil, totalGB: nil)
    var fraction: Double? {
        guard let usedGB, let totalGB, usedGB.isFinite, totalGB.isFinite,
              usedGB >= 0, totalGB > 0 else { return nil }
        return min(usedGB / totalGB, 1)
    }
    var display: String {
        guard let usedGB, let totalGB, fraction != nil else { return "— / —" }
        return "\(usedGB.formatted(.number.precision(.fractionLength(0...1)))) / \(totalGB.formatted(.number.precision(.fractionLength(0...1)))) GB"
    }
}

struct NexleapInterest: Identifiable, Equatable, Sendable {
    let id: String
    let english: String
    let chinese: String
    func title(in language: D1AppLanguage) -> String { language.text(english, chinese) }
    func matches(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || english.localizedStandardContains(trimmed) || chinese.localizedStandardContains(trimmed)
    }
    static let catalog: [Self] = [
        .init(id: "running", english: "Running", chinese: "跑步"),
        .init(id: "fishing", english: "Fishing", chinese: "钓鱼"),
        .init(id: "dog_walking", english: "Dog walking", chinese: "遛狗"),
        .init(id: "gardening", english: "Gardening", chinese: "园艺"),
        .init(id: "cycling", english: "Cycling", chinese: "骑行"),
        .init(id: "citywalk", english: "Citywalk", chinese: "城市漫步"),
        .init(id: "food_dining", english: "Food & dining", chinese: "美食"),
        .init(id: "family", english: "Family", chinese: "家人"),
        .init(id: "photography", english: "Photography", chinese: "摄影"),
        .init(id: "travel", english: "Travel", chinese: "旅行")
    ]
    static var validIDs: Set<String> { Set(catalog.map(\.id)) }
}
