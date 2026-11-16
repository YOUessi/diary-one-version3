import Foundation

/// A retry creates a new revision; polling cannot reopen a terminal job.
enum V4JobTransition {
    static func shouldApply(current: String, incoming: String) throws -> Bool {
        let known: Set<String> = ["pending", "processing", "succeeded", "failed"]
        guard known.contains(current), known.contains(incoming) else { throw V4IntegrationError.invalidResponse }
        if current == "succeeded" || current == "failed" { return false }
        if current == "processing" && incoming == "pending" { return false }
        return true
    }
}
