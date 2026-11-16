import Foundation

enum JobRecoveryStateError: Error, Equatable, Sendable {
    case invalidRecord, resultUnavailable, invalidResultReference, revisionExhausted
}

/// APP097 / BE001 C05+C07: durable facts for one claimed attempt, not permission to resubmit.
/// Attempt and Job revisions are independent. This record stores no media or credentials.
struct JobRecoveryRecord: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let authorization: JobServiceAuthorization
    let context: JobServiceContext
    private(set) var localRevision: Int
    private(set) var latestAttempt: JobServiceAttempt?
    private(set) var latestJob: JobServiceJob?
    private(set) var cancelRequestedLocally: Bool
    private(set) var preventedStart: Bool
    private(set) var reconciliationRequired: Bool
    private(set) var savedResultID: String?

    init(authorization: JobServiceAuthorization, context: JobServiceContext) {
        // Old readers ignore new Codable fields but explicitly reject schema 2.
        // Never let a rollback silently discard the original profile's limit.
        schemaVersion = authorization.profileMaxResultBytes == nil ? 1 : 2
        self.authorization = authorization
        self.context = context
        localRevision = 1
        latestAttempt = nil
        latestJob = nil
        cancelRequestedLocally = false
        preventedStart = false
        reconciliationRequired = false
        savedResultID = nil
    }

    var canReceiveResult: Bool {
        guard !preventedStart, !reconciliationRequired,
              latestJob?.state == "COMPLETED", latestJob?.result != nil else { return false }
        return (try? validate()) != nil
    }

    func validate() throws {
        guard localRevision >= 1 else { throw JobRecoveryStateError.invalidRecord }
        try authorization.validate()
        switch schemaVersion {
        case 1:
            guard authorization.contractID == JobServiceValidation.contractV01,
                  authorization.profileMaxResultBytes == nil else { throw JobRecoveryStateError.invalidRecord }
        case 2:
            guard authorization.profileMaxResultBytes != nil else { throw JobRecoveryStateError.invalidRecord }
        default:
            throw JobRecoveryStateError.invalidRecord
        }
        try context.validate(authorization: authorization)
        try latestAttempt?.validate(context: context, authorization: authorization)
        try latestJob?.validate(context: context, authorization: authorization)
        if let attemptID = latestAttempt?.jobID, let jobID = latestJob?.jobID, attemptID != jobID {
            throw JobRecoveryStateError.invalidRecord
        }
        if latestAttempt?.admissionState == "REJECTED", latestJob != nil {
            throw JobRecoveryStateError.invalidRecord
        }
        let hasAcceptedProof = latestAttempt?.cancelEffect == "PREVENTED_START"
            || latestJob?.cancelEffect == "PREVENTED_START"
        guard !hasAcceptedProof || preventedStart,
              !preventedStart || hasAcceptedProof || reconciliationRequired else {
            throw JobRecoveryStateError.invalidRecord
        }
        if preventedStart, let job = latestJob,
           job.state != "QUEUED", job.state != "CANCELLED", !reconciliationRequired {
            throw JobRecoveryStateError.invalidRecord
        }
        if let savedResultID {
            guard Self.isSHA256(savedResultID), latestJob?.state == "COMPLETED", latestJob?.result != nil else {
                throw JobRecoveryStateError.invalidRecord
            }
        }
    }

    mutating func merge(attempt incoming: JobServiceAttempt) throws {
        try validate()
        try incoming.validate(context: context, authorization: authorization)
        if let boundID = boundJobID, let incomingID = incoming.jobID, incomingID != boundID {
            try quarantine(proof: incoming.cancelEffect == "PREVENTED_START")
            return
        }
        if let previous = latestAttempt, incoming.revision < previous.revision { return }
        if let previous = latestAttempt, incoming.revision == previous.revision {
            if incoming != previous { try quarantine(proof: incoming.cancelEffect == "PREVENTED_START") }
            return
        }
        if let previous = latestAttempt {
            guard Self.allowsAdmissionTransition(from: previous.admissionState, to: incoming.admissionState),
                  previous.jobID == nil || previous.jobID == incoming.jobID,
                  !previous.cancelRequested || incoming.cancelRequested else {
                try quarantine(proof: incoming.cancelEffect == "PREVENTED_START")
                return
            }
        }
        if incoming.admissionState == "REJECTED", latestJob != nil {
            try quarantine()
            return
        }
        let proof = incoming.cancelEffect == "PREVENTED_START"
        if proof, let job = latestJob, job.state != "QUEUED", job.state != "CANCELLED" {
            try quarantine(proof: true)
            return
        }
        var next = self
        next.latestAttempt = incoming
        next.preventedStart = preventedStart || proof
        try commit(next)
    }

    mutating func merge(job incoming: JobServiceJob) throws {
        try validate()
        try incoming.validate(context: context, authorization: authorization)
        // A different Job is not an older revision of the bound resource.
        if let boundID = boundJobID, incoming.jobID != boundID {
            try quarantine(proof: incoming.cancelEffect == "PREVENTED_START")
            return
        }
        if let previous = latestJob, incoming.revision < previous.revision { return }
        if let previous = latestJob, incoming.revision == previous.revision {
            if incoming != previous { try quarantine(proof: incoming.cancelEffect == "PREVENTED_START") }
            return
        }
        if preventedStart {
            // A delayed admission response cannot revoke a separately recorded cancellation proof.
            if incoming.state == "QUEUED" { return }
            if incoming.state != "CANCELLED" { try quarantine(); return }
        }
        if latestAttempt?.admissionState == "REJECTED" {
            try quarantine(proof: incoming.cancelEffect == "PREVENTED_START")
            return
        }
        if let previous = latestJob {
            guard Self.allowsJobTransition(from: previous.state, to: incoming.state),
                  Self.effectRank(incoming.externalEffectState) >= Self.effectRank(previous.externalEffectState),
                  !previous.cancelRequested || incoming.cancelRequested,
                  previous.result == nil || previous.result == incoming.result else {
                try quarantine(proof: incoming.cancelEffect == "PREVENTED_START")
                return
            }
        }
        var next = self
        next.latestJob = incoming
        next.preventedStart = preventedStart || incoming.cancelEffect == "PREVENTED_START"
        try commit(next)
    }

    /// This must be journaled before a business-cancel request; cancelling transport never calls it.
    mutating func requestCancellation() throws {
        try validate()
        guard !cancelRequestedLocally else { return }
        var next = self
        next.cancelRequestedLocally = true
        try commit(next)
    }

    /// The identifier refers to an already-saved research result, not text or newly generated content.
    mutating func markResultSaved(id: String) throws {
        try validate()
        guard Self.isSHA256(id) else { throw JobRecoveryStateError.invalidResultReference }
        if let savedResultID {
            guard savedResultID == id else { throw JobRecoveryStateError.invalidResultReference }
            return
        }
        guard canReceiveResult else { throw JobRecoveryStateError.resultUnavailable }
        var next = self
        next.savedResultID = id
        try commit(next)
    }

    private var boundJobID: UUID? { latestJob?.jobID ?? latestAttempt?.jobID }

    private mutating func quarantine(proof: Bool = false) throws {
        var next = self
        next.reconciliationRequired = true
        next.preventedStart = preventedStart || proof
        try commit(next)
    }

    private mutating func commit(_ proposed: Self) throws {
        guard proposed != self else { return }
        guard localRevision < Int.max else { throw JobRecoveryStateError.revisionExhausted }
        var next = proposed
        next.localRevision = localRevision + 1
        try next.validate()
        self = next
    }

    private static func allowsAdmissionTransition(from old: String, to new: String) -> Bool {
        if old == new { return true }
        switch old {
        case "RECEIVING": return ["ACCEPTED", "REJECTED", "CANCELLED", "RECONCILIATION_REQUIRED"].contains(new)
        case "ACCEPTED": return new == "CANCELLED"
        case "RECONCILIATION_REQUIRED": return ["ACCEPTED", "REJECTED", "CANCELLED"].contains(new)
        default: return false
        }
    }

    private static func allowsJobTransition(from old: String, to new: String) -> Bool {
        if old == new { return true }
        switch old {
        // Polling may skip intermediate RUNNING; compare reachability, not every worker event.
        case "QUEUED": return ["RUNNING", "COMPLETED", "FAILED", "CANCELLED", "RECONCILIATION_REQUIRED"].contains(new)
        case "RUNNING": return ["COMPLETED", "FAILED", "RECONCILIATION_REQUIRED"].contains(new)
        case "RECONCILIATION_REQUIRED": return ["COMPLETED", "FAILED"].contains(new)
        default: return false
        }
    }

    private static func effectRank(_ value: String) -> Int {
        switch value {
        case "NOT_STARTED": return 0
        case "POSSIBLY_INCURRED": return 1
        case "REPORTED": return 2
        default: return -1 // The DTO validator rejects unknown values before any comparison.
        }
    }

    private static func isSHA256(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
