import Foundation

enum DayProcessingPhase: String, Codable, Sendable {
    case idle = "IDLE"
    case preparingEvidence = "PREPARING_EVIDENCE"
    case uploading = "UPLOADING"
    case queued = "QUEUED"
    case processing = "PROCESSING"
    case ready = "READY"
    case delayed = "DELAYED"
    case failed = "FAILED"
}

enum MemoryPipelineMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case localInteractionPreview = "LOCAL_INTERACTION_PREVIEW"
    case cloudJobR2 = "CLOUD_JOB_R2"
    // Retained only so existing staged-preview run archives continue to decode.
    case x02StagedPreview = "X02_STAGED_PREVIEW"
    // Retained only so existing APP-ENG-010 run archives continue to decode.
    case x01Research = "X01_RESEARCH"

    static let allCases: [MemoryPipelineMode] = [
        .localInteractionPreview,
        .cloudJobR2
    ]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .localInteractionPreview: "On-device interaction preview"
        case .cloudJobR2: "R2 resumable cloud job"
        case .x02StagedPreview: "X02 staged real-media preview"
        case .x01Research: "Historical X01 research preview"
        }
    }

    var shortLabel: String {
        switch self {
        case .localInteractionPreview: "Local preview"
        case .cloudJobR2: "Cloud Job R2"
        case .x02StagedPreview: "Cloud X02"
        case .x01Research: "Historical X01"
        }
    }

    var explanation: String {
        switch self {
        case .localInteractionPreview:
            "Runs the complete product interaction locally with deterministic editorial placeholders. It validates the app, not algorithm quality."
        case .cloudJobR2:
            "Runs the pinned R2 pipeline as one resumable cloud job after explicit upload confirmation. It is an Internal staging path, not Production."
        case .x02StagedPreview:
            "Runs the current staged real-media research pipeline. It preserves stage lineage and cost evidence, but is explicitly not Production and does not execute S13."
        case .x01Research:
            "Historical archive compatibility only. X01 is no longer selectable for new runs."
        }
    }
}

struct DayProcessingState: Codable, Equatable, Sendable {
    let day: LocalDay
    let phase: DayProcessingPhase
    let revisionID: String?
    let progressFraction: Double?
    let userMessage: String?
    let updatedAt: Date
}

enum MemoryMediaKind: String, Codable, Sendable {
    case photo = "PHOTO"
    case live2s = "LIVE_2S"
    case video5s = "VIDEO_5S"
}

struct DiaryMoment: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let rawAssetID: UUID
    let mediaKind: MemoryMediaKind
    let mediaReference: String
    let capturedAt: Date
    let caption: String?
    let confidence: Double?
    let evidenceFrameIDs: [String]?
    let rawAssetIDs: [UUID]?
    let observationIDs: [String]?
    let sequenceIndex: Int?
    let roles: [String]?
    let timeLabel: String?

    init(
        id: String,
        rawAssetID: UUID,
        mediaKind: MemoryMediaKind,
        mediaReference: String,
        capturedAt: Date,
        caption: String? = nil,
        confidence: Double? = nil,
        evidenceFrameIDs: [String]? = nil,
        rawAssetIDs: [UUID]? = nil,
        observationIDs: [String]? = nil,
        sequenceIndex: Int? = nil,
        roles: [String]? = nil,
        timeLabel: String? = nil
    ) {
        self.id = id
        self.rawAssetID = rawAssetID
        self.mediaKind = mediaKind
        self.mediaReference = mediaReference
        self.capturedAt = capturedAt
        self.caption = caption
        self.confidence = confidence
        self.evidenceFrameIDs = evidenceFrameIDs
        self.rawAssetIDs = rawAssetIDs
        self.observationIDs = observationIDs
        self.sequenceIndex = sequenceIndex
        self.roles = roles
        self.timeLabel = timeLabel
    }
}

enum DiaryEvidenceClaimType: String, Codable, Hashable, Sendable {
    case observed = "OBSERVED"
    case derived = "DERIVED"
}

struct DiaryEvidenceClaim: Codable, Hashable, Sendable {
    let text: String
    let type: DiaryEvidenceClaimType
    let evidenceFrameIDs: [String]
}

struct DiaryResearchObservation: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let rawAssetID: UUID
    let evidenceFrameIDs: [String]
    let observedFacts: [String]
    let uncertainty: String
    let confidence: Double
}

enum DiaryEvidenceSupportGrade: String, Codable, Hashable, Sendable {
    case strong = "STRONG"
    case moderate = "MODERATE"
    case weak = "WEAK"
    case limited = "LIMITED"
}

struct DiaryGroundedFact: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let text: String
    let evidenceFrameIDs: [String]
    let supportGrade: DiaryEvidenceSupportGrade
}

enum DiaryObservationStatus: String, Codable, Hashable, Sendable {
    case observed = "OBSERVED"
    case partial = "PARTIAL"
    case insufficientEvidence = "INSUFFICIENT_EVIDENCE"
    case failed = "FAILED"
}

struct DiaryFieldDegradation: Codable, Hashable, Sendable {
    let jsonFieldPath: String
    let validationRuleID: String
    let action: String
    let originalValueSentinel: String
}

struct DiaryStagedObservation: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let rawAssetID: UUID
    let sourceAssetID: String
    let mediaKind: String
    let status: DiaryObservationStatus
    let facts: [DiaryGroundedFact]
    let settingCode: String
    let activityCode: String
    let episodeCode: String
    let subjectCodes: [String]
    let motifs: [String]
    let eventKind: String
    let eventSalience: String
    let qualityScore: Double
    let limitations: [String]
    let degradedFields: [DiaryFieldDegradation]?
    let evidenceFrameIDs: [String]
}

struct DiarySelectedMedia: Codable, Hashable, Sendable {
    let rawAssetID: UUID
    let sourceAssetID: String
    let observationID: String
    let role: String
    let sourceMediaKind: String
    let previewFormat: String
    let evidenceFrameIDs: [String]
    let qualityScore: Double
    let motifs: [String]
}

struct DiaryStageStatus: Codable, Hashable, Sendable {
    let stage: String
    let status: String
    let reasonCodes: [String]
}

struct DiaryStageMetric: Codable, Hashable, Sendable {
    let stage: String
    let durationMS: Double
    let modelCalls: Int
    let inputTokens: Int
    let outputTokens: Int
    let estimatedCostUSD: Double
    let provider: String?
    let model: String?
    let requestID: String?
    let modelFrameCount: Int?
    let pricingBasis: String?
}

struct DiaryDecisionCounts: Codable, Hashable, Sendable {
    let assetCount: Int
    let acceptedObservationCount: Int
    let fieldDegradedObservationCount: Int?
    let insufficientEvidenceObservationCount: Int?
    let failedObservationCount: Int?
    let momentCount: Int
    let chapterCandidateCount: Int
    let selectedChapterCountBeforeWriter: Int
    let publishedPreviewChapterCount: Int
    let ahaCandidateCount: Int
    let selectedAhaCountBeforeWriter: Int
    let publishedPreviewAhaCount: Int
}

struct DiaryStagedPreviewTrace: Codable, Hashable, Sendable {
    let experiment: String
    let executionMode: String
    let observationSemanticContractVersion: String?
    let observationSemanticContractSHA256: String?
    let fieldDegradationContractVersion: String?
    let fieldDegradationContractSHA256: String?
    let evaluationRunMode: String?
    let crossRunSemanticCacheUsed: Bool?
    let inputBundleVersion: String?
    let evidenceProfileVersion: String?
    let provider: String
    let model: String
    let runID: String
    let requestID: String
    let requestIDs: [String]
    let modelCalls: Int
    let assetCount: Int
    let evidenceFrameCount: Int
    let modelFrameCount: Int
    let uploadedBytes: Int
    let modelEvidenceBytes: Int
    let originalsUploaded: Int
    let inputTokens: Int
    let outputTokens: Int
    let latencySeconds: Double
    let estimatedCostUSD: Double
    let totalDurationMS: Double
    let stageMetricScope: String
    let s13Status: String
    let stageMetrics: [DiaryStageMetric]
    let stageStatuses: [DiaryStageStatus]
    let decisionCounts: DiaryDecisionCounts
    let decisionTraceSHA256: String
    let decisionTraceJSON: Data
    let responseSHA256: String
}

struct DiaryChapter: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let story: String
    let timeLabel: String
    let tagIDs: [String]
    let momentIDs: [String]
    let heroMomentID: String
    let userNote: String?
    let confidence: Double?
    let evidenceFrameIDs: [String]?
    let claims: [DiaryEvidenceClaim]?
    let candidateID: String?
    let heroAssetID: UUID?
    let selectedMedia: [DiarySelectedMedia]?
    let evidenceSupport: DiaryEvidenceSupportGrade?
    let groundedClaims: [DiaryGroundedFact]?
    let publicationStatus: String?

    init(
        id: String,
        title: String,
        story: String,
        timeLabel: String,
        tagIDs: [String],
        momentIDs: [String],
        heroMomentID: String,
        userNote: String?,
        confidence: Double? = nil,
        evidenceFrameIDs: [String]? = nil,
        claims: [DiaryEvidenceClaim]? = nil,
        candidateID: String? = nil,
        heroAssetID: UUID? = nil,
        selectedMedia: [DiarySelectedMedia]? = nil,
        evidenceSupport: DiaryEvidenceSupportGrade? = nil,
        groundedClaims: [DiaryGroundedFact]? = nil,
        publicationStatus: String? = nil
    ) {
        self.id = id
        self.title = title
        self.story = story
        self.timeLabel = timeLabel
        self.tagIDs = tagIDs
        self.momentIDs = momentIDs
        self.heroMomentID = heroMomentID
        self.userNote = userNote
        self.confidence = confidence
        self.evidenceFrameIDs = evidenceFrameIDs
        self.claims = claims
        self.candidateID = candidateID
        self.heroAssetID = heroAssetID
        self.selectedMedia = selectedMedia
        self.evidenceSupport = evidenceSupport
        self.groundedClaims = groundedClaims
        self.publicationStatus = publicationStatus
    }
}

struct DiaryAha: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let momentLine: String
    let timeLabel: String
    let tagIDs: [String]
    let heroMomentID: String
    let title: String?
    let momentIDs: [String]?
    let confidence: Double?
    let evidenceFrameIDs: [String]?
    let claims: [DiaryEvidenceClaim]?
    let candidateID: String?
    let heroAssetID: UUID?
    let selectedMedia: [DiarySelectedMedia]?
    let evidenceSupport: DiaryEvidenceSupportGrade?
    let groundedClaims: [DiaryGroundedFact]?
    let publicationStatus: String?

    init(
        id: String,
        momentLine: String,
        timeLabel: String,
        tagIDs: [String],
        heroMomentID: String,
        title: String? = nil,
        momentIDs: [String]? = nil,
        confidence: Double? = nil,
        evidenceFrameIDs: [String]? = nil,
        claims: [DiaryEvidenceClaim]? = nil,
        candidateID: String? = nil,
        heroAssetID: UUID? = nil,
        selectedMedia: [DiarySelectedMedia]? = nil,
        evidenceSupport: DiaryEvidenceSupportGrade? = nil,
        groundedClaims: [DiaryGroundedFact]? = nil,
        publicationStatus: String? = nil
    ) {
        self.id = id
        self.momentLine = momentLine
        self.timeLabel = timeLabel
        self.tagIDs = tagIDs
        self.heroMomentID = heroMomentID
        self.title = title
        self.momentIDs = momentIDs
        self.confidence = confidence
        self.evidenceFrameIDs = evidenceFrameIDs
        self.claims = claims
        self.candidateID = candidateID
        self.heroAssetID = heroAssetID
        self.selectedMedia = selectedMedia
        self.evidenceSupport = evidenceSupport
        self.groundedClaims = groundedClaims
        self.publicationStatus = publicationStatus
    }
}

enum DiaryDayState: String, Codable, Sendable {
    case chapterDay = "CHAPTER_DAY"
    case highlightDay = "HIGHLIGHT_DAY"
    case emptyDay = "EMPTY_DAY"
    case pipelineBlocked = "PIPELINE_BLOCKED"
}

struct DiaryResearchTrace: Codable, Hashable, Sendable {
    let experiment: String
    let provider: String
    let model: String
    let requestID: String
    let modelCalls: Int
    let assetCount: Int
    let evidenceFrameCount: Int
    let modelFrameCount: Int
    let uploadedBytes: Int
    let originalsUploaded: Int
    let inputTokens: Int
    let outputTokens: Int
    let latencySeconds: Double
    let estimatedCostUSD: Double
    let pricingCurrency: String
    let inputRatePerMillion: Double
    let outputRatePerMillion: Double
    let nativeCurrencyPerUSD: Double
    let estimatedCostNative: Double
    let pricingBasis: String
    let responseSHA256: String
    let observationCount: Int
    let admittedClaimCount: Int
}

struct DiaryDayResult: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let day: LocalDay
    let revisionID: String
    let pipelineVersion: String
    let state: DiaryDayState
    let moments: [DiaryMoment]
    let chapters: [DiaryChapter]
    let ahas: [DiaryAha]
    let acceptedAt: Date
    let researchObservations: [DiaryResearchObservation]?
    let researchTrace: DiaryResearchTrace?
    let stagedObservations: [DiaryStagedObservation]?
    let stagedTrace: DiaryStagedPreviewTrace?

    init(
        id: String,
        day: LocalDay,
        revisionID: String,
        pipelineVersion: String,
        state: DiaryDayState,
        moments: [DiaryMoment],
        chapters: [DiaryChapter],
        ahas: [DiaryAha],
        acceptedAt: Date,
        researchObservations: [DiaryResearchObservation]? = nil,
        researchTrace: DiaryResearchTrace? = nil,
        stagedObservations: [DiaryStagedObservation]? = nil,
        stagedTrace: DiaryStagedPreviewTrace? = nil
    ) {
        self.id = id
        self.day = day
        self.revisionID = revisionID
        self.pipelineVersion = pipelineVersion
        self.state = state
        self.moments = moments
        self.chapters = chapters
        self.ahas = ahas
        self.acceptedAt = acceptedAt
        self.researchObservations = researchObservations
        self.researchTrace = researchTrace
        self.stagedObservations = stagedObservations
        self.stagedTrace = stagedTrace
    }
}

struct DiaryPipelineRun: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let day: LocalDay
    let mode: MemoryPipelineMode
    let startedAt: Date
    var updatedAt: Date
    var phase: DayProcessingPhase
    var evidenceBundleID: UUID?
    var remoteJobID: String?
    var resultID: String?
    var errorMessage: String?
}

struct DiaryPipelineRequest: Codable, Sendable {
    let day: LocalDay
    let rawAssetIDs: [UUID]
    let revisionKind: String
}

protocol DiaryPipelineGateway: Sendable {
    func start(_ request: DiaryPipelineRequest) async throws -> String
    func status(jobID: String) async throws -> DayProcessingState
    func result(jobID: String) async throws -> DiaryDayResult
}

protocol DeviceCapabilityClient: Sendable {
    var isAvailable: Bool { get async }
}

struct UnavailableDeviceCapabilityClient: DeviceCapabilityClient {
    var isAvailable: Bool { get async { false } }
}
