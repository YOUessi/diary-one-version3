import Foundation

/// Shared by Diary and the local search source. This is not algorithm admission.
enum DiaryResultSelection {
    static func latestByDay(_ results: [DiaryDayResult]) -> [LocalDay: DiaryDayResult] {
        var latest: [LocalDay: DiaryDayResult] = [:]
        for result in results {
            // Persisted ISO-8601 timestamps may tie within one second.
            // The last append is the newest revision when those timestamps tie.
            if let existing = latest[result.day], existing.acceptedAt > result.acceptedAt { continue }
            latest[result.day] = result
        }
        return latest
    }
}
