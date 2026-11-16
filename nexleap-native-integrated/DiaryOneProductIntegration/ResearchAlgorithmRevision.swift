import Foundation

/// Immutable, bundled algorithm identities. Choosing a revision does not enable
/// a server or authorize model calls. R1 remains the default for existing data.
enum ResearchAlgorithmRevision: String, Codable, Sendable {
    case r1
    case r2

    var candidate: String {
        switch self {
        case .r1: "codex_app_20260904_r1"
        case .r2: "codex_app_20260904_r2"
        }
    }

    var inputSHA256: String {
        switch self {
        case .r1: "b2b6772a617d21a1f570b7c875203e947e4b0c0720e04b2b9839f4ff9cc7340f"
        case .r2: "217eae77733df52bf50505525a70a9e0cf754f69c59d68055afb471a81d99726"
        }
    }

    var outputSHA256: String {
        switch self {
        case .r1: "8ac32d76ec0a62170407a377fc46532c0cfc584e747a79178109e0724996d2b8"
        case .r2: "10f8c36cc0548873cc7a1c88cd8216da167fbb6f05ac9bd83768f61729679b13"
        }
    }

    var sourceSHA256: String {
        switch self {
        case .r1: "4996c6ee6ce8a6f3c32061a7765126e353bb210f8fc0317674769f737c66b827"
        case .r2: "f27855e67c4aca3b010c012a66ea0bf1ec2b4c6018d1b8800c6d26245b9bc138"
        }
    }

    var bundleVersion: String {
        switch self {
        case .r1: "DIARY_ONE_APP_LIBRARY_BUNDLE_V03"
        case .r2: "DIARY_ONE_APP_LIBRARY_BUNDLE_V04"
        }
    }

    var spatialTransform: String {
        switch self {
        case .r1: "CENTER_CROP_ASPECT_FILL"
        case .r2: "ASPECT_FIT_LETTERBOX"
        }
    }

    var evidenceDirectoryName: String {
        switch self {
        case .r1: "ResearchEvidenceV03"
        case .r2: "ResearchEvidenceV04"
        }
    }

    var attemptDirectoryName: String {
        switch self {
        case .r1: "X02ResearchAttemptsV1"
        case .r2: "X02ResearchAttemptsR2V1"
        }
    }

    var inputSchemaResourceName: String {
        switch self {
        case .r1: "X02V041InputSchema"
        case .r2: "X02R2InputSchema"
        }
    }

    var outputSchemaResourceName: String {
        switch self {
        case .r1: "X02V041ResultSchema"
        case .r2: "X02R2ResultSchema"
        }
    }

    /// R1 has no complete policy receipt contract. It is intentionally not
    /// relabeled as the R2 policy set when opening an old attempt.
    var requiredRuntimePolicies: [String: String]? {
        switch self {
        case .r1: nil
        case .r2: [
            "chapter_selection_response": "DIARY_ONE_X02_CHAPTER_SELECTION_RESPONSE_V02",
            "aha_pair_conflict": "DIARY_ONE_X02_AHA_PAIR_CONFLICT_V02",
            "content_brief": "DIARY_ONE_X02_CONTENT_BRIEF_V01",
            "writer_exit": "DIARY_ONE_X02_WRITER_EXIT_V02",
            "subject_granularity": "DIARY_ONE_X02_SUBJECT_GRANULARITY_V02"
        ]
        }
    }
}
