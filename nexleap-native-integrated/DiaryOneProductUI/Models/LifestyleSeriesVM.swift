import Foundation

/// Presentation contract, not a clustering algorithm or a server transport schema.
/// A series must carry traceable memories across dates, not merely a shared tag.
struct LifestyleSeriesVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let summary: String
    let evidence: [LifestyleEvidenceVM]
    var category: String? = nil
    var cover: DiaryMediaVM? = nil
    var rangeLabel: String? = nil
    var metrics: [LifestyleMetricVM] = []
    var observations: [LifestyleObservationVM] = []
    var isIllustrative = false

    var distinctDayCount: Int { Set(evidence.map(\.dayID)).count }
    var hasTraceableEvidence: Bool {
        !id.isEmpty && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !evidence.isEmpty && evidence.allSatisfy { !$0.memoryID.isEmpty && !$0.dayID.isEmpty }
    }
}

struct LifestyleEvidenceVM: Identifiable, Equatable, Hashable, Sendable {
    let memoryID: String
    let dayID: String
    let title: String
    var reference: MemoryReference? = nil
    var cover: DiaryMediaVM? = nil
    var id: String { "\(dayID)/\(memoryID)" }
}

/// A nullable measurement is omitted, never replaced with zero. Its source is
/// supplied alongside the number; a tag or a few demo clips cannot prove a habit.
struct LifestyleMetricVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let value: String
    let label: String
    let sourceLabel: String
}

struct LifestyleObservationVM: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let detail: String
    let evidenceIDs: [String]
}
