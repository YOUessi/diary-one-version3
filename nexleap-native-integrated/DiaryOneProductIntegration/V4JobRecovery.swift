import Foundation

/// Decides which saved failure still needs an explicit retry. It never submits
/// a job, regenerates content or changes the frozen page presentation states.
enum V4JobRecovery {
    static func latestFailure(in revisions: [V4SavedRevision], scope: String,
                              localPendingDays: Set<String>, excludingJobIDs: Set<String> = []) throws -> V4SavedRevision? {
        guard UUID(uuidString: scope) != nil else { throw V4IntegrationError.configuration }
        for saved in revisions {
            guard saved.scope == scope, UUID(uuidString: saved.jobID) != nil,
                  UUID(uuidString: saved.revisionID) != nil,
                  isValidDay(saved.day),
                  saved.createdAt.timeIntervalSince1970.isFinite,
                  ["pending", "processing", "succeeded", "failed"].contains(saved.status) else {
                throw V4IntegrationError.invalidResponse
            }
        }
        let ordered = revisions.sorted(by: precedes)
        var consideredDays = Set<String>()
        for failed in ordered where failed.status == "failed" {
            // The newest failed input for a date owns recovery. Do not offer an
            // older subset when the latest failure was already acknowledged.
            guard consideredDays.insert(failed.day).inserted,
                  !excludingJobIDs.contains(failed.jobID),
                  !localPendingDays.contains(failed.day) else { continue }
            let sameDay = revisions.filter { $0.day == failed.day }
            guard !sameDay.contains(where: { ["pending", "processing"].contains($0.status) }),
                  !sameDay.contains(where: { $0.status == "succeeded" && $0.result != nil && $0.createdAt > failed.createdAt }) else { continue }
            return failed
        }
        return nil
    }
    /// Stable tie breaking is ordering, not proof of a newer real-world event.
    static func precedes(_ lhs: V4SavedRevision, _ rhs: V4SavedRevision) -> Bool {
        lhs.createdAt == rhs.createdAt ? lhs.revisionID < rhs.revisionID : lhs.createdAt > rhs.createdAt
    }
    static func isValidDay(_ value: String) -> Bool {
        guard value.count == 10, let date = LocalDay(rawValue: value).date(in: .current) else { return false }
        return LocalDay(date: date, timeZone: .current).rawValue == value
    }
}
