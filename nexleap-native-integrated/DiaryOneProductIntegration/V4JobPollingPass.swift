import Foundation

/// Isolate only a malformed job response. Authentication, rate limits and
/// transport failures remain service-wide; a blocked job is not a failed job.
enum V4JobPollingPass {
    struct Result: Sendable { let status: String; let missingRemoteJob: Bool }

    @MainActor static func run(_ revisions: [V4SavedRevision], excluding blocked: Set<String>,
        isCurrent: () -> Bool,
        poll: (V4SavedRevision) async throws -> Result,
        onResult: (V4SavedRevision, Result) -> Void,
        onProtocolFailure: (V4SavedRevision) -> Void) async throws {
        for saved in revisions where !blocked.contains(saved.jobID) {
            try Task.checkCancellation()
            guard isCurrent() else { throw CancellationError() }
            do {
                let result = try await poll(saved)
                try Task.checkCancellation()
                guard isCurrent() else { throw CancellationError() }
                onResult(saved, result)
            } catch V4IntegrationError.invalidResponse {
                try Task.checkCancellation()
                guard isCurrent() else { throw CancellationError() }
                onProtocolFailure(saved)
            }
        }
    }

    static func pausesOnlySubmission(_ error: Error) -> Bool {
        switch error {
        case V4IntegrationError.unavailableModel, V4IntegrationError.resourceLimit,
             V4IntegrationError.invalidLocalMedia, V4IntegrationError.invalidResponse,
             V4IntegrationError.incompatibleBackend:
            return true
        case let V4IntegrationError.server(status):
            return [400, 403, 404, 409, 413, 422].contains(status)
        default:
            return false
        }
    }

    static func canFinish(active: [V4SavedRevision], blocked: Set<String>, hasQueuedInput: Bool,
                          submissionPaused: Bool = false) -> Bool {
        // Unknown remote work still owns its submission slot. Do not manufacture
        // failures or free slots merely because its response is unreadable.
        let hasPollable = active.contains { !blocked.contains($0.jobID) }
        return !hasPollable && (submissionPaused || !hasQueuedInput || active.count >= 2)
    }
}
