import CryptoKit
import Foundation

struct X02ServerConfiguration: Equatable, Sendable {
    let serverURL: URL
    let bearerToken: String
}

struct X02HealthStatus: Equatable, Sendable {
    let provider: String
    let model: String
    let maximumAssets: Int
    let modelReady: Bool

    var summary: String {
        modelReady
            ? "Staged preview ready · \(provider) / \(model) · up to \(maximumAssets) items"
            : "X02 server reached, but the staged model gateway is not ready"
    }
}

enum X02StagedClientError: LocalizedError {
    case invalidServerURL
    case insecureServerURL
    case unexpectedHealthContract
    case modelNotReady
    case assetLimit(limit: Int, actual: Int)
    case unsafeFramePath(String)
    case missingFrame(String)
    case invalidEvidence(String)
    case uploadTooLarge(Int)
    case responseTooLarge(Int)
    case server(status: Int, message: String)
    case invalidResult(String)

    var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return "Enter the root URL of an X02 staged-preview server."
        case .insecureServerURL:
            return "A device-visible X02 server must use HTTPS."
        case .unexpectedHealthContract:
            return "The server does not expose the accepted Diary One X02/V03 contract."
        case .modelNotReady:
            return "The X02 server is reachable, but its staged model gateway is not ready."
        case let .assetLimit(limit, actual):
            return "This X02 server accepts up to \(limit) items; this day contains \(actual)."
        case let .unsafeFramePath(path):
            return "The evidence bundle contains an unsafe frame path: \(path)."
        case let .missingFrame(path):
            return "An evidence frame is missing: \(path)."
        case let .invalidEvidence(message):
            return "The local Evidence bundle failed integrity validation: \(message)"
        case let .uploadTooLarge(bytes):
            return "The staged-preview upload is too large (\(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)))."
        case let .responseTooLarge(bytes):
            return "The X02 response exceeded the App admission limit (\(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)))."
        case let .server(status, message):
            return "X02 returned \(status): \(message)"
        case let .invalidResult(message):
            return "X02 returned a result that Diary One rejected: \(message)"
        }
    }
}

actor X02StagedPipelineClient {
    static let schemaVersion = "DIARY_ONE_X02_STAGED_PREVIEW_V03"
    static let experiment = "X02_STAGED_REAL_MEDIA_PREVIEW"
    static let pipelineVersion = "X02_STAGED_REAL_MEDIA_PREVIEW_V03"
    static let observationSemanticContractVersion = "DIARY_ONE_X02_OBSERVATION_COMPATIBILITY_V02"
    static let observationSemanticContractSHA256 = "75f898d7b6fccbe1d3f831f97f772c27eeb74dd474b031c5fa660f782079635e"
    static let fieldDegradationContractVersion = "DIARY_ONE_X02_FIELD_DEGRADATION_V01"
    static let fieldDegradationContractSHA256 = "310156a23edb7f5e8d898862824f30b68376c2c5fdb0d24ad6b857666ef63117"
    static let evaluationRunMode = "FRESH_FULL_RUN"
    static let appLibraryBundleVersion = "DIARY_ONE_APP_LIBRARY_BUNDLE_V02"
    static let phoneTestEvidenceProfileVersion = "PHONE_TEST_DURATION_WINDOWS_V01"
    static let healthExecutionMode = "X02_STAGED_REAL_MEDIA_PREVIEW_NOT_PRODUCTION"
    static let resultExecutionMode = "STAGED_REAL_MEDIA_PREVIEW_NOT_PRODUCTION"
    static let previewPath = "/x02/v0.3/preview"
    static let sidecarPath = "/x02/v0.3/run-sidecar"
    static let contractBasis = "CANONICAL_V1_25_S00_S13"
    static let historicalX01SchemaVersion = "DIARY_ONE_X01_PREVIEW_V01"
    static let historicalX02SchemaVersion = "DIARY_ONE_X02_STAGED_PREVIEW_V01"
    static let historicalX02PipelineVersion = "X02_STAGED_REAL_MEDIA_PREVIEW_V01"
    static let historicalX02V02SchemaVersion = "DIARY_ONE_X02_STAGED_PREVIEW_V02"
    static let historicalX02V02PipelineVersion = "X02_STAGED_REAL_MEDIA_PREVIEW_V02"
    static let maximumRequestBytes = 512 * 1_024 * 1_024
    static let maximumResponseBytes = 16 * 1_024 * 1_024
    static let maximumDecisionTraceBytes = 8 * 1_024 * 1_024
    static let maximumChapters = 4
    static let maximumAhas = 3

    private let session: URLSession
    private let decoder: JSONDecoder

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 600
        configuration.timeoutIntervalForResource = 900
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        self.session = URLSession(configuration: configuration)
        self.decoder = JSONDecoder()
    }

    func health(configuration: X02ServerConfiguration) async throws -> X02HealthStatus {
        let baseURL = try validatedBaseURL(configuration.serverURL)
        var request = URLRequest(url: baseURL.appendingPathComponent("health"))
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        authorize(&request, token: configuration.bearerToken)
        let (data, response) = try await session.data(for: request)
        let http = try httpResponse(response)
        guard 200..<300 ~= http.statusCode else {
            throw serverError(status: http.statusCode, data: data)
        }
        return try admitHealthResponse(data)
    }

    func admitHealthResponse(_ data: Data) throws -> X02HealthStatus {
        let payload: X02HealthPayload
        do {
            payload = try decoder.decode(X02HealthPayload.self, from: data)
        } catch {
            throw X02StagedClientError.unexpectedHealthContract
        }

        guard
            payload.status == "ok",
            payload.schemaVersion == Self.schemaVersion,
            payload.experiment == Self.experiment,
            payload.experimental,
            !payload.leaderboardEligible,
            !payload.productionReady,
            payload.maximumAssets > 0,
            payload.maximumAssets <= 240,
            payload.previewPath == Self.previewPath,
            payload.runSidecarPath == Self.sidecarPath,
            payload.observationSemanticContractVersion == Self.observationSemanticContractVersion,
            payload.observationSemanticContractSHA256 == Self.observationSemanticContractSHA256,
            payload.fieldDegradationContractVersion == Self.fieldDegradationContractVersion,
            payload.fieldDegradationContractSHA256 == Self.fieldDegradationContractSHA256,
            payload.evaluationRunMode == Self.evaluationRunMode,
            !payload.crossRunSemanticCacheUsed,
            payload.appLibraryBundleVersion == Self.appLibraryBundleVersion,
            payload.phoneTestEvidenceProfileVersion == Self.phoneTestEvidenceProfileVersion,
            payload.contractBasis == Self.contractBasis,
            payload.executionMode == Self.healthExecutionMode,
            payload.pipelineVersion == Self.pipelineVersion,
            payload.stagedRealMediaPreviewImplemented,
            !payload.fullStagedPipelineImplemented,
            !payload.s13Executed,
            payload.runAuditEnabled,
            payload.failedRunAuditEnabled,
            payload.granularObservationValidation,
            payload.fieldLevelObservationDegradation,
            payload.durationAwarePhoneTestEvidence,
            payload.maximumSidecarBytes > 0,
            payload.historicalX01.schemaVersion == Self.historicalX01SchemaVersion,
            payload.historicalX01.previewPath == "/x01/v0.1/preview",
            payload.historicalX01.runSidecarPath == "/x01/v0.1/run-sidecar",
            payload.historicalX01.executionMode == "HISTORICAL_COMPATIBILITY_BRIDGE",
            nonEmpty(payload.provider),
            nonEmpty(payload.model),
            !isFixtureProvider(payload.provider)
        else {
            throw X02StagedClientError.unexpectedHealthContract
        }

        return X02HealthStatus(
            provider: payload.provider,
            model: payload.model,
            maximumAssets: payload.maximumAssets,
            modelReady: payload.modelReady
        )
    }

    func process(
        bundle: AppLibraryEvidenceBundle,
        rawAssets: [RawAsset],
        configuration: X02ServerConfiguration,
        verifiedHealth: X02HealthStatus
    ) async throws -> DiaryDayResult {
        guard verifiedHealth.modelReady else { throw X02StagedClientError.modelNotReady }
        guard bundle.manifest.assets.count <= verifiedHealth.maximumAssets else {
            throw X02StagedClientError.assetLimit(
                limit: verifiedHealth.maximumAssets,
                actual: bundle.manifest.assets.count
            )
        }

        _ = try manifestContext(bundle: bundle, rawAssets: rawAssets)
        let baseURL = try validatedBaseURL(configuration.serverURL)
        let boundary = "DiaryOneX02Boundary-\(UUID().uuidString)"
        let manifestData = try Data(contentsOf: bundle.manifestURL, options: .mappedIfSafe)
        var body = Data()
        appendPart(
            name: "manifest",
            filename: "bundle.json",
            contentType: "application/json",
            data: manifestData,
            boundary: boundary,
            to: &body
        )

        let rootPath = bundle.directory.standardizedFileURL.path + "/"
        for asset in bundle.manifest.assets {
            for frame in asset.frames {
                let frameURL = bundle.directory
                    .appendingPathComponent(frame.relativePath)
                    .standardizedFileURL
                guard frameURL.path.hasPrefix(rootPath) else {
                    throw X02StagedClientError.unsafeFramePath(frame.relativePath)
                }
                guard FileManager.default.fileExists(atPath: frameURL.path) else {
                    throw X02StagedClientError.missingFrame(frame.relativePath)
                }
                let frameData = try Data(contentsOf: frameURL, options: .mappedIfSafe)
                let expectedByteCount = frame.byteCount
                guard
                    expectedByteCount > 0,
                    frameData.count == Int(expectedByteCount),
                    sha256(frameData).lowercased() == frame.sha256.lowercased()
                else {
                    throw X02StagedClientError.invalidEvidence("Frame \(frame.frameID) does not match its byte/hash record.")
                }
                appendPart(
                    name: frame.frameID,
                    filename: frameURL.lastPathComponent,
                    contentType: "image/jpeg",
                    data: frameData,
                    boundary: boundary,
                    to: &body
                )
                guard body.count <= Self.maximumRequestBytes else {
                    throw X02StagedClientError.uploadTooLarge(body.count)
                }
            }
        }
        append("--\(boundary)--\r\n", to: &body)

        var request = URLRequest(
            url: baseURL.appendingPathComponent(String(Self.previewPath.dropFirst()))
        )
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        authorize(&request, token: configuration.bearerToken)
        let (data, response) = try await session.upload(for: request, from: body)
        let http = try httpResponse(response)
        guard 200..<300 ~= http.statusCode else {
            throw serverError(status: http.statusCode, data: data)
        }
        guard data.count <= Self.maximumResponseBytes else {
            throw X02StagedClientError.responseTooLarge(data.count)
        }
        return try admitResultResponse(
            data,
            bundle: bundle,
            rawAssets: rawAssets,
            verifiedHealth: verifiedHealth
        )
    }

    func admitResultResponse(
        _ data: Data,
        bundle: AppLibraryEvidenceBundle,
        rawAssets: [RawAsset],
        verifiedHealth: X02HealthStatus
    ) throws -> DiaryDayResult {
        guard data.count <= Self.maximumResponseBytes else {
            throw X02StagedClientError.responseTooLarge(data.count)
        }
        let payload: X02ResultPayload
        do {
            payload = try decoder.decode(X02ResultPayload.self, from: data)
        } catch {
            throw X02StagedClientError.invalidResult("The response JSON does not match X02 Staged Preview V03.")
        }
        let manifestData = try Data(contentsOf: bundle.manifestURL, options: .mappedIfSafe)
        let decisionTraceJSON = try canonicalDecisionTrace(from: data)
        let context = try manifestContext(bundle: bundle, rawAssets: rawAssets)
        return try admittedResult(
            payload,
            bundle: bundle,
            context: context,
            verifiedHealth: verifiedHealth,
            expectedManifestHash: sha256(manifestData),
            responseSHA256: sha256(data),
            decisionTraceJSON: decisionTraceJSON
        )
    }

    private func admittedResult(
        _ payload: X02ResultPayload,
        bundle: AppLibraryEvidenceBundle,
        context: ManifestContext,
        verifiedHealth: X02HealthStatus,
        expectedManifestHash: String,
        responseSHA256: String,
        decisionTraceJSON: Data
    ) throws -> DiaryDayResult {
        guard
            payload.schemaVersion == Self.schemaVersion,
            payload.experiment == Self.experiment,
            payload.experimental,
            !payload.leaderboardEligible,
            !payload.productionReady,
            payload.observationSemanticContractVersion == Self.observationSemanticContractVersion,
            payload.observationSemanticContractSHA256 == Self.observationSemanticContractSHA256,
            payload.fieldDegradationContractVersion == Self.fieldDegradationContractVersion,
            payload.fieldDegradationContractSHA256 == Self.fieldDegradationContractSHA256,
            payload.evaluationRunMode == Self.evaluationRunMode,
            !payload.crossRunSemanticCacheUsed
        else {
            throw X02StagedClientError.invalidResult("The X02 identity or staged-preview safety flags changed.")
        }
        guard
            payload.sessionID.lowercased() == bundle.id.uuidString.lowercased(),
            payload.bundleManifestSHA256.lowercased() == expectedManifestHash.lowercased(),
            timelineDate(payload.timelineDate, belongsTo: bundle)
        else {
            throw X02StagedClientError.invalidResult("The result does not belong to the submitted immutable day bundle.")
        }
        guard verifiedHealth.modelReady else { throw X02StagedClientError.modelNotReady }

        let decision = try validateDecisionTracePrelude(
            payload.decisionTrace,
            context: context
        )

        var observationIDs = Set<String>()
        var sourceAssetIDs = Set<String>()
        var factIDs = Set<String>()
        var stagedObservations: [DiaryStagedObservation] = []
        var stagedByID: [String: DiaryStagedObservation] = [:]
        var observationIDByAsset: [UUID: String] = [:]
        var factByID: [String: DiaryGroundedFact] = [:]
        var factOwnerByID: [String: String] = [:]

        for remote in payload.observations {
            guard
                UUID(uuidString: remote.id) != nil,
                observationIDs.insert(remote.id).inserted,
                sourceAssetIDs.insert(remote.sourceAssetID).inserted,
                let rawAssetID = UUID(uuidString: remote.assetID),
                let manifestAsset = context.manifestByID[rawAssetID],
                manifestAsset.assetID == remote.sourceAssetID,
                manifestAsset.mediaKind == remote.mediaKind,
                observationIDByAsset.updateValue(remote.id, forKey: rawAssetID) == nil
            else {
                throw X02StagedClientError.invalidResult("An Observation has an unknown or duplicate Asset identity.")
            }
            guard let status = DiaryObservationStatus(rawValue: remote.status) else {
                throw X02StagedClientError.invalidResult("An Observation has an unknown terminal status.")
            }

            let allowedFrames = context.presentedFrameIDsByAsset[rawAssetID] ?? []
            var facts: [DiaryGroundedFact] = []
            var factFrameUnion = Set<String>()
            for remoteFact in remote.facts {
                guard
                    UUID(uuidString: remoteFact.factID) != nil,
                    factIDs.insert(remoteFact.factID).inserted,
                    nonEmpty(remoteFact.text),
                    let support = DiaryEvidenceSupportGrade(rawValue: remoteFact.supportGrade),
                    support != .limited
                else {
                    throw X02StagedClientError.invalidResult("An Observation Fact has an invalid identity, text, or support grade.")
                }
                let frames = try uniqueReferences(remoteFact.evidenceFrameIDs, field: "Fact Evidence")
                guard frames.isSubset(of: allowedFrames) else {
                    throw X02StagedClientError.invalidResult("A Fact cites a Frame not presented for its own Asset.")
                }
                let fact = DiaryGroundedFact(
                    id: remoteFact.factID,
                    text: remoteFact.text,
                    evidenceFrameIDs: remoteFact.evidenceFrameIDs,
                    supportGrade: support
                )
                facts.append(fact)
                factFrameUnion.formUnion(frames)
                factByID[fact.id] = fact
                factOwnerByID[fact.id] = remote.id
            }
            if status == .observed || status == .partial {
                guard !facts.isEmpty else {
                    throw X02StagedClientError.invalidResult("An accepted Observation has no grounded Facts.")
                }
            }
            let observationFrames = try uniqueReferences(
                remote.evidenceFrameIDs,
                field: "Observation Evidence",
                allowEmpty: true
            )
            guard observationFrames == factFrameUnion else {
                throw X02StagedClientError.invalidResult("Observation Evidence does not equal its grounded Fact union.")
            }
            guard
                unitInterval(remote.qualityScore),
                nonEmpty(remote.settingCode),
                nonEmpty(remote.activityCode),
                nonEmpty(remote.episodeCode),
                nonEmpty(remote.eventKind),
                nonEmpty(remote.eventSalience),
                remote.subjectCodes.allSatisfy(nonEmpty),
                remote.motifs.allSatisfy(nonEmpty),
                remote.limitations.allSatisfy(nonEmpty),
                Set(remote.subjectCodes).count == remote.subjectCodes.count,
                Set(remote.motifs).count == remote.motifs.count
            else {
                throw X02StagedClientError.invalidResult("An Observation contains invalid taxonomy, quality, or limitation data.")
            }
            var degradationKeys = Set<String>()
            let degradedFields = try remote.degradedFields.map { item -> DiaryFieldDegradation in
                let key = "\(item.jsonFieldPath)|\(item.validationRuleID)|\(item.action)"
                guard
                    nonEmpty(item.jsonFieldPath),
                    item.jsonFieldPath.hasPrefix("$.observations"),
                    item.validationRuleID.hasPrefix("X02V"),
                    nonEmpty(item.action),
                    item.originalValueSentinel.hasPrefix("<"),
                    item.originalValueSentinel.hasSuffix(">"),
                    degradationKeys.insert(key).inserted
                else {
                    throw X02StagedClientError.invalidResult("An Observation contains an invalid or duplicate field-degradation record.")
                }
                return DiaryFieldDegradation(
                    jsonFieldPath: item.jsonFieldPath,
                    validationRuleID: item.validationRuleID,
                    action: item.action,
                    originalValueSentinel: item.originalValueSentinel
                )
            }
            guard degradedFields.isEmpty || status != .observed else {
                throw X02StagedClientError.invalidResult("A field-degraded Observation cannot retain OBSERVED status.")
            }
            let observation = DiaryStagedObservation(
                id: remote.id,
                rawAssetID: rawAssetID,
                sourceAssetID: remote.sourceAssetID,
                mediaKind: remote.mediaKind,
                status: status,
                facts: facts,
                settingCode: remote.settingCode,
                activityCode: remote.activityCode,
                episodeCode: remote.episodeCode,
                subjectCodes: remote.subjectCodes,
                motifs: remote.motifs,
                eventKind: remote.eventKind,
                eventSalience: remote.eventSalience,
                qualityScore: remote.qualityScore,
                limitations: remote.limitations,
                degradedFields: degradedFields,
                evidenceFrameIDs: remote.evidenceFrameIDs
            )
            stagedObservations.append(observation)
            stagedByID[observation.id] = observation
        }
        guard
            sourceAssetIDs == Set(context.manifestByID.values.map(\.assetID)),
            observationIDs == Set(decision.roleByObservationID.keys)
        else {
            throw X02StagedClientError.invalidResult("X02 did not return exactly one accounted Observation per submitted Asset.")
        }

        var moments: [DiaryMoment] = []
        var momentIDs = Set<String>()
        var partitionedObservationIDs = Set<String>()
        var momentIDByObservation: [String: String] = [:]
        for (expectedIndex, remote) in payload.moments.enumerated() {
            guard
                UUID(uuidString: remote.id) != nil,
                momentIDs.insert(remote.id).inserted,
                remote.sequenceIndex == expectedIndex,
                nonEmpty(remote.timeLabel)
            else {
                throw X02StagedClientError.invalidResult("A Moment has an invalid identity, order, or time label.")
            }
            let memberIDs = try uniqueReferences(remote.observationIDs, field: "Moment Observations")
            guard memberIDs.allSatisfy({ stagedByID[$0] != nil }) else {
                throw X02StagedClientError.invalidResult("A Moment references an unknown Observation.")
            }
            guard partitionedObservationIDs.isDisjoint(with: memberIDs) else {
                throw X02StagedClientError.invalidResult("The Moment partition repeats an Observation.")
            }
            partitionedObservationIDs.formUnion(memberIDs)
            let members = remote.observationIDs.compactMap { stagedByID[$0] }
            guard
                remote.assetIDs.count == members.count,
                remote.sourceAssetIDs.count == members.count,
                remote.roles.count == members.count
            else {
                throw X02StagedClientError.invalidResult("A Moment’s member lineage arrays do not align.")
            }
            var rawAssetIDs: [UUID] = []
            for index in members.indices {
                let member = members[index]
                guard
                    let remoteAssetID = UUID(uuidString: remote.assetIDs[index]),
                    remoteAssetID == member.rawAssetID,
                    remote.sourceAssetIDs[index] == member.sourceAssetID,
                    remote.roles[index] == decision.roleByObservationID[member.id]
                else {
                    throw X02StagedClientError.invalidResult("A Moment’s Asset or role lineage conflicts with its Observations.")
                }
                rawAssetIDs.append(member.rawAssetID)
                momentIDByObservation[member.id] = remote.id
            }
            guard
                Set(remote.episodeCodes) == Set(members.map(\.episodeCode)),
                Set(remote.settingCodes) == Set(members.map(\.settingCode)),
                Set(remote.activityCodes) == Set(members.map(\.activityCode))
            else {
                throw X02StagedClientError.invalidResult("A Moment’s semantic code ledger conflicts with its Observations.")
            }
            guard let primaryAssetID = rawAssetIDs.first,
                  let primaryRaw = context.rawByID[primaryAssetID] else {
                throw X02StagedClientError.invalidResult("A Moment has no resolvable primary Asset.")
            }
            let capturedAt = rawAssetIDs.compactMap { context.rawByID[$0]?.capturedAt }.min() ?? primaryRaw.capturedAt
            let evidenceFrames = Array(Set(members.flatMap(\.evidenceFrameIDs))).sorted()
            moments.append(DiaryMoment(
                id: remote.id,
                rawAssetID: primaryAssetID,
                mediaKind: primaryRaw.kind == .video ? .video5s : .photo,
                mediaReference: primaryRaw.relativeMediaPath,
                capturedAt: capturedAt,
                evidenceFrameIDs: evidenceFrames,
                rawAssetIDs: rawAssetIDs,
                observationIDs: remote.observationIDs,
                sequenceIndex: remote.sequenceIndex,
                roles: remote.roles,
                timeLabel: remote.timeLabel
            ))
        }
        guard partitionedObservationIDs == observationIDs else {
            throw X02StagedClientError.invalidResult("The Moment partition does not account for every Observation exactly once.")
        }

        guard payload.chapters.count <= Self.maximumChapters, payload.ahas.count <= Self.maximumAhas else {
            throw X02StagedClientError.invalidResult("X02 returned more staged Memories than its accepted preview capacity.")
        }
        var editorialIDs = Set<String>()
        var candidateIDs = Set<String>()
        var chapterMomentIDs = Set<String>()
        var chapters: [DiaryChapter] = []
        for remote in payload.chapters {
            guard
                editorialIDs.insert(remote.id).inserted,
                candidateIDs.insert(remote.candidateID).inserted,
                decision.selectedChapterCandidateIDs.contains(remote.candidateID)
            else {
                throw X02StagedClientError.invalidResult("A Chapter has a duplicate or unselected editorial identity.")
            }
            let validated = try validateMemory(
                remote,
                kind: .chapter,
                context: context,
                stagedByID: stagedByID,
                factByID: factByID,
                factOwnerByID: factOwnerByID,
                momentIDs: momentIDs,
                momentIDByObservation: momentIDByObservation
            )
            guard chapterMomentIDs.isDisjoint(with: validated.momentIDs) else {
                throw X02StagedClientError.invalidResult("Selected Chapters overlap the same staged Moment.")
            }
            chapterMomentIDs.formUnion(validated.momentIDs)
            chapters.append(DiaryChapter(
                id: remote.id,
                title: remote.title,
                story: remote.story,
                timeLabel: remote.timeLabel,
                tagIDs: remote.tags,
                momentIDs: remote.momentIDs,
                heroMomentID: validated.heroMomentID,
                userNote: nil,
                evidenceFrameIDs: remote.evidenceFrameIDs,
                candidateID: remote.candidateID,
                heroAssetID: validated.heroAssetID,
                selectedMedia: validated.selectedMedia,
                evidenceSupport: validated.evidenceSupport,
                groundedClaims: validated.claims,
                publicationStatus: remote.publicationStatus
            ))
        }

        var ahas: [DiaryAha] = []
        for remote in payload.ahas {
            guard
                editorialIDs.insert(remote.id).inserted,
                candidateIDs.insert(remote.candidateID).inserted,
                decision.selectedAhaCandidateIDs.contains(remote.candidateID)
            else {
                throw X02StagedClientError.invalidResult("An Aha has a duplicate or unselected editorial identity.")
            }
            let validated = try validateMemory(
                remote,
                kind: .aha,
                context: context,
                stagedByID: stagedByID,
                factByID: factByID,
                factOwnerByID: factOwnerByID,
                momentIDs: momentIDs,
                momentIDByObservation: momentIDByObservation
            )
            ahas.append(DiaryAha(
                id: remote.id,
                momentLine: remote.story,
                timeLabel: remote.timeLabel,
                tagIDs: remote.tags,
                heroMomentID: validated.heroMomentID,
                title: remote.title,
                momentIDs: remote.momentIDs,
                evidenceFrameIDs: remote.evidenceFrameIDs,
                candidateID: remote.candidateID,
                heroAssetID: validated.heroAssetID,
                selectedMedia: validated.selectedMedia,
                evidenceSupport: validated.evidenceSupport,
                groundedClaims: validated.claims,
                publicationStatus: remote.publicationStatus
            ))
        }

        let state: DiaryDayState
        switch payload.outputMode {
        case "CHAPTER_DAY":
            guard !chapters.isEmpty else {
                throw X02StagedClientError.invalidResult("A Chapter Day must contain at least one Chapter.")
            }
            state = .chapterDay
        case "HIGHLIGHT_DAY":
            guard chapters.isEmpty, ahas.count == 1 else {
                throw X02StagedClientError.invalidResult("A Highlight Day must contain exactly one Aha and no Chapters.")
            }
            state = .highlightDay
        case "EMPTY_DAY":
            guard chapters.isEmpty, ahas.isEmpty else {
                throw X02StagedClientError.invalidResult("An Empty Day cannot contain Chapters or Ahas.")
            }
            state = .emptyDay
        case "PIPELINE_BLOCKED":
            let counts = payload.decisionTrace.counts
            guard
                chapters.isEmpty,
                ahas.isEmpty,
                payload.decisionTrace.blockedMemories.isNonEmptyArray,
                counts.selectedChapterCountBeforeWriter + counts.selectedAhaCountBeforeWriter > 0,
                counts.publishedPreviewChapterCount == 0,
                counts.publishedPreviewAhaCount == 0
            else {
                throw X02StagedClientError.invalidResult(
                    "A Pipeline-blocked Day must retain blocked selected Memory evidence without published output."
                )
            }
            state = .pipelineBlocked
        default:
            throw X02StagedClientError.invalidResult("The X02 output mode is unknown.")
        }

        let acceptedObservationCount = stagedObservations.filter {
            $0.status == .observed || $0.status == .partial
        }.count
        let fieldDegradedObservationCount = stagedObservations.filter {
            !($0.degradedFields ?? []).isEmpty
        }.count
        let insufficientEvidenceObservationCount = stagedObservations.filter {
            $0.status == .insufficientEvidence
        }.count
        let failedObservationCount = stagedObservations.filter {
            $0.status == .failed
        }.count
        let trace = try validateTrace(
            payload.trace,
            decisionTrace: payload.decisionTrace,
            context: context,
            health: verifiedHealth,
            observationCount: stagedObservations.count,
            acceptedObservationCount: acceptedObservationCount,
            fieldDegradedObservationCount: fieldDegradedObservationCount,
            insufficientEvidenceObservationCount: insufficientEvidenceObservationCount,
            failedObservationCount: failedObservationCount,
            momentCount: moments.count,
            chapterCount: chapters.count,
            ahaCount: ahas.count,
            decisionTraceJSON: decisionTraceJSON,
            responseSHA256: responseSHA256
        )

        return DiaryDayResult(
            id: "x02-\(trace.runID)-\(responseSHA256.prefix(12))",
            day: bundle.day,
            revisionID: responseSHA256,
            pipelineVersion: payload.trace.pipelineVersion,
            state: state,
            moments: moments,
            chapters: chapters,
            ahas: ahas,
            acceptedAt: Date(),
            stagedObservations: stagedObservations,
            stagedTrace: trace
        )
    }

    private enum MemoryKind {
        case chapter
        case aha
    }

    private struct ValidatedMemory {
        let heroMomentID: String
        let heroAssetID: UUID
        let momentIDs: Set<String>
        let selectedMedia: [DiarySelectedMedia]
        let claims: [DiaryGroundedFact]
        let evidenceSupport: DiaryEvidenceSupportGrade
    }

    private func validateMemory(
        _ remote: X02ResultPayload.Memory,
        kind: MemoryKind,
        context: ManifestContext,
        stagedByID: [String: DiaryStagedObservation],
        factByID: [String: DiaryGroundedFact],
        factOwnerByID: [String: String],
        momentIDs: Set<String>,
        momentIDByObservation: [String: String]
    ) throws -> ValidatedMemory {
        guard
            UUID(uuidString: remote.id) != nil,
            UUID(uuidString: remote.candidateID) != nil,
            nonEmpty(remote.title),
            nonEmpty(remote.story),
            nonEmpty(remote.timeLabel),
            remote.publicationStatus == "STAGED_PREVIEW_VALIDATED",
            remote.tags.count <= 4,
            remote.tags.allSatisfy(nonEmpty),
            Set(remote.tags).count == remote.tags.count
        else {
            throw X02StagedClientError.invalidResult("A staged Memory has invalid editorial fields.")
        }
        let memoryMomentIDs = try uniqueReferences(remote.momentIDs, field: "Memory Moments")
        guard memoryMomentIDs.isSubset(of: momentIDs) else {
            throw X02StagedClientError.invalidResult("A staged Memory references an unknown Moment.")
        }
        guard let heroAssetID = UUID(uuidString: remote.heroAssetID), context.rawByID[heroAssetID] != nil else {
            throw X02StagedClientError.invalidResult("A staged Memory has an unknown Hero Asset.")
        }

        let requiredMediaCount: ClosedRange<Int> = kind == .chapter ? 3...5 : 1...1
        guard requiredMediaCount.contains(remote.selectedMedia.count) else {
            throw X02StagedClientError.invalidResult(
                kind == .chapter
                    ? "A staged Chapter must select three to five preview media."
                    : "A staged Aha must select exactly one preview medium."
            )
        }
        var selectedAssetIDs = Set<UUID>()
        var heroCount = 0
        var selectedMedia: [DiarySelectedMedia] = []
        var heroMomentID: String?
        for media in remote.selectedMedia {
            guard
                let assetID = UUID(uuidString: media.assetID),
                selectedAssetIDs.insert(assetID).inserted,
                let observation = stagedByID[media.observationID],
                observation.rawAssetID == assetID,
                observation.sourceAssetID == media.sourceAssetID,
                context.manifestByID[assetID]?.mediaKind == media.mediaKind,
                media.previewFormat == "PHOTO_EVIDENCE",
                unitInterval(media.qualityScore),
                abs(media.qualityScore - observation.qualityScore) < 0.000_001,
                Set(media.motifs) == Set(observation.motifs),
                let memberMomentID = momentIDByObservation[observation.id],
                memoryMomentIDs.contains(memberMomentID)
            else {
                throw X02StagedClientError.invalidResult("Selected media conflicts with its Asset, Observation, or Moment lineage.")
            }
            let frames = try uniqueReferences(media.evidenceFrameIDs, field: "Selected-media Evidence")
            guard frames.isSubset(of: Set(observation.evidenceFrameIDs)) else {
                throw X02StagedClientError.invalidResult("Selected media cites Evidence outside its Observation.")
            }
            switch kind {
            case .chapter:
                guard media.role == "HERO" || media.role == "SUPPORT" else {
                    throw X02StagedClientError.invalidResult("A Chapter selected-media role is invalid.")
                }
                if media.role == "HERO" {
                    heroCount += 1
                    heroMomentID = memberMomentID
                    guard assetID == heroAssetID else {
                        throw X02StagedClientError.invalidResult("The Chapter Hero does not match hero_asset_id.")
                    }
                }
            case .aha:
                guard media.role == "CORE", assetID == heroAssetID else {
                    throw X02StagedClientError.invalidResult("The Aha CORE medium does not match hero_asset_id.")
                }
                heroCount += 1
                heroMomentID = memberMomentID
            }
            selectedMedia.append(DiarySelectedMedia(
                rawAssetID: assetID,
                sourceAssetID: media.sourceAssetID,
                observationID: media.observationID,
                role: media.role,
                sourceMediaKind: media.mediaKind,
                previewFormat: media.previewFormat,
                evidenceFrameIDs: media.evidenceFrameIDs,
                qualityScore: media.qualityScore,
                motifs: media.motifs
            ))
        }
        guard heroCount == 1, let heroMomentID else {
            throw X02StagedClientError.invalidResult("A staged Memory must have exactly one resolvable Hero/Core medium.")
        }

        let claimIDs = try uniqueReferences(remote.claims.map(\.factID), field: "Memory Claims")
        guard !claimIDs.isEmpty else {
            throw X02StagedClientError.invalidResult("A staged Memory has no grounded Claims.")
        }
        var claims: [DiaryGroundedFact] = []
        var claimFrameUnion = Set<String>()
        for remoteClaim in remote.claims {
            guard
                let fact = factByID[remoteClaim.factID],
                fact.text == remoteClaim.text,
                fact.evidenceFrameIDs == remoteClaim.evidenceFrameIDs,
                fact.supportGrade.rawValue == remoteClaim.supportGrade,
                let ownerObservationID = factOwnerByID[fact.id],
                let ownerMomentID = momentIDByObservation[ownerObservationID],
                memoryMomentIDs.contains(ownerMomentID)
            else {
                throw X02StagedClientError.invalidResult("A Memory Claim is not an exact member Fact.")
            }
            claims.append(fact)
            claimFrameUnion.formUnion(fact.evidenceFrameIDs)
        }
        let memoryFrames = try uniqueReferences(remote.evidenceFrameIDs, field: "Memory Evidence")
        guard memoryFrames == claimFrameUnion else {
            throw X02StagedClientError.invalidResult("Memory Evidence does not equal its Claim Evidence union.")
        }
        guard let evidenceSupport = DiaryEvidenceSupportGrade(rawValue: remote.evidenceSupport),
              evidenceSupport != .weak,
              expectedMemorySupport(claims) == evidenceSupport else {
            throw X02StagedClientError.invalidResult("Memory evidence_support conflicts with its grounded Claims.")
        }
        return ValidatedMemory(
            heroMomentID: heroMomentID,
            heroAssetID: heroAssetID,
            momentIDs: memoryMomentIDs,
            selectedMedia: selectedMedia,
            claims: claims,
            evidenceSupport: evidenceSupport
        )
    }

    private struct DecisionPrelude {
        let roleByObservationID: [String: String]
        let selectedChapterCandidateIDs: Set<String>
        let selectedAhaCandidateIDs: Set<String>
    }

    private func validateDecisionTracePrelude(
        _ trace: X02ResultPayload.DecisionTrace,
        context: ManifestContext
    ) throws -> DecisionPrelude {
        guard
            trace.traceType == "AUDITABLE_STAGE_DECISION_EVIDENCE",
            !trace.containsHiddenReasoning,
            nonEmpty(trace.scopeNote),
            trace.evidenceSelection.strategy == "PHOTO_ONE_FRAME_VIDEO_DURATION_AWARE_WINDOWS_IN_BALANCED_ASSET_BATCHES",
            trace.evidenceSelection.inputOrderBiasPrevention,
            trace.evidenceSelection.selected.count == context.presentations.count
        else {
            throw X02StagedClientError.invalidResult("The X02 decision-trace identity or Evidence strategy changed.")
        }
        for (index, pair) in zip(trace.evidenceSelection.selected, context.presentations).enumerated() {
            let (remote, expected) = pair
            guard
                remote.selectionOrder == index,
                UUID(uuidString: remote.assetID) == expected.assetID,
                remote.sourceAssetID == expected.sourceAssetID,
                remote.frameID == expected.frameID,
                remote.mediaKind == expected.mediaKind,
                remote.windowIndex == expected.windowIndex,
                remote.windowCount == expected.windowCount,
                remote.sampleRole == expected.sampleRole,
                remote.canonicalOffsetMS == expected.canonicalOffsetMS,
                remote.sourceTimestampMS == expected.sourceTimestampMS,
                remote.reasonCode == expected.reasonCode
            else {
                throw X02StagedClientError.invalidResult("The decision trace changed the exact per-Asset Evidence exposure policy.")
            }
        }

        var roleByObservationID: [String: String] = [:]
        var roleSourceAssetIDs = Set<String>()
        for role in trace.observationRoles {
            guard
                UUID(uuidString: role.observationID) != nil,
                ["KEEP", "CONTEXT_ONLY", "DROP"].contains(role.role),
                nonEmpty(role.reasonCode),
                roleByObservationID.updateValue(role.role, forKey: role.observationID) == nil,
                roleSourceAssetIDs.insert(role.sourceAssetID).inserted
            else {
                throw X02StagedClientError.invalidResult("The decision trace contains an invalid or duplicate Observation role.")
            }
        }
        guard roleSourceAssetIDs == Set(context.manifestByID.values.map(\.assetID)) else {
            throw X02StagedClientError.invalidResult("The decision trace does not assign exactly one role per submitted Asset.")
        }

        let selectedChapterIDs = try candidateSelectionIDs(
            trace.chapterSetSelection.selectedCandidateIDs,
            ledgers: trace.chapterCandidates,
            field: "Chapter"
        )
        let selectedAhaIDs = try candidateSelectionIDs(
            trace.ahaSetSelection.selectedCandidateIDs,
            ledgers: trace.ahaCandidates,
            field: "Aha"
        )
        return DecisionPrelude(
            roleByObservationID: roleByObservationID,
            selectedChapterCandidateIDs: selectedChapterIDs,
            selectedAhaCandidateIDs: selectedAhaIDs
        )
    }

    private func candidateSelectionIDs(
        _ values: [String],
        ledgers: [X02ResultPayload.CandidateLedger],
        field: String
    ) throws -> Set<String> {
        let selected = try uniqueReferences(values, field: "\(field) selected candidates", allowEmpty: true)
        let ledgerSelected = Set(ledgers.compactMap { ledger -> String? in
            guard ledger.validationStatus == "PASSED", ledger.selectionStatus == "SELECTED" else { return nil }
            return ledger.candidateID
        })
        guard selected == ledgerSelected, selected.allSatisfy({ UUID(uuidString: $0) != nil }) else {
            throw X02StagedClientError.invalidResult("The \(field) set selection conflicts with its candidate ledger.")
        }
        return selected
    }

    private func validateTrace(
        _ remote: X02ResultPayload.Trace,
        decisionTrace: X02ResultPayload.DecisionTrace,
        context: ManifestContext,
        health: X02HealthStatus,
        observationCount: Int,
        acceptedObservationCount: Int,
        fieldDegradedObservationCount: Int,
        insufficientEvidenceObservationCount: Int,
        failedObservationCount: Int,
        momentCount: Int,
        chapterCount: Int,
        ahaCount: Int,
        decisionTraceJSON: Data,
        responseSHA256: String
    ) throws -> DiaryStagedPreviewTrace {
        guard
            UUID(uuidString: remote.runID) != nil,
            remote.pipelineVersion == Self.pipelineVersion,
            remote.executionMode == Self.resultExecutionMode,
            remote.evaluationRunMode == Self.evaluationRunMode,
            !remote.crossRunSemanticCacheUsed,
            remote.inputBundleVersion == Self.appLibraryBundleVersion,
            remote.evidenceProfileVersion == Self.phoneTestEvidenceProfileVersion,
            remote.provider == health.provider,
            remote.model == health.model,
            !isFixtureProvider(remote.provider),
            nonEmpty(remote.requestID),
            !remote.requestIDs.isEmpty,
            Set(remote.requestIDs).count == remote.requestIDs.count,
            remote.requestIDs.allSatisfy(nonEmpty),
            remote.requestID == remote.requestIDs.last,
            remote.modelCalls > 0,
            remote.modelCalls == remote.requestIDs.count,
            remote.assetCount == context.manifestByID.count,
            remote.evidenceFrameCount == context.presentations.count,
            remote.modelFrameCount == context.presentations.count,
            remote.uploadedBytes == context.uploadedBytes,
            remote.modelEvidenceBytes == context.modelEvidenceBytes,
            remote.originalsUploaded == 0,
            remote.inputTokens >= 0,
            remote.outputTokens >= 0,
            nonNegativeFinite(remote.latencySeconds),
            nonNegativeFinite(remote.estimatedCostUSD),
            nonNegativeFinite(remote.totalDurationMS),
            nonEmpty(remote.stageMetricScope),
            remote.s13Status == "NOT_EXECUTED_IN_WEB_PREVIEW"
        else {
            throw X02StagedClientError.invalidResult("The X02 run trace failed App-side identity or aggregate admission.")
        }

        var stageNames = Set<String>()
        var modelCalls = 0
        var inputTokens = 0
        var outputTokens = 0
        var estimatedCost = 0.0
        var metricRequestIDs: [String] = []
        var stageMetrics: [DiaryStageMetric] = []
        for metric in remote.stageMetrics {
            guard
                nonEmpty(metric.stage),
                stageNames.insert(metric.stage).inserted,
                nonNegativeFinite(metric.durationMS),
                metric.modelCalls >= 0,
                metric.inputTokens >= 0,
                metric.outputTokens >= 0,
                nonNegativeFinite(metric.estimatedCostUSD)
            else {
                throw X02StagedClientError.invalidResult("A stage metric is invalid or duplicated.")
            }
            if metric.modelCalls > 0 {
                guard
                    metric.modelCalls == 1,
                    metric.provider == remote.provider,
                    metric.model == remote.model,
                    metric.requestID.map(nonEmpty) == true,
                    metric.modelFrameCount ?? 0 >= 0,
                    metric.pricingBasis.map(nonEmpty) == true
                else {
                    throw X02StagedClientError.invalidResult("A model stage metric is missing provider/request/cost lineage.")
                }
                metricRequestIDs.append(metric.requestID ?? "")
            } else {
                guard metric.requestID == nil else {
                    throw X02StagedClientError.invalidResult("A deterministic stage metric unexpectedly carries a request ID.")
                }
            }
            modelCalls += metric.modelCalls
            inputTokens += metric.inputTokens
            outputTokens += metric.outputTokens
            estimatedCost += metric.estimatedCostUSD
            stageMetrics.append(DiaryStageMetric(
                stage: metric.stage,
                durationMS: metric.durationMS,
                modelCalls: metric.modelCalls,
                inputTokens: metric.inputTokens,
                outputTokens: metric.outputTokens,
                estimatedCostUSD: metric.estimatedCostUSD,
                provider: metric.provider,
                model: metric.model,
                requestID: metric.requestID,
                modelFrameCount: metric.modelFrameCount,
                pricingBasis: metric.pricingBasis
            ))
        }
        let requiredMetricStages: Set<String> = [
            "S00_S02_BUNDLE_LOAD",
            "S04_DETERMINISTIC_VALIDATION",
            "S05_S07_STRUCTURE_PROPOSAL",
            "S03_S07_DETERMINISTIC_STRUCTURE",
            "S08_S09_SET_SELECTION",
            "S10_MEDIA_EDITORIAL",
            "S11_DETERMINISTIC_VALIDATION",
            "S12_FINAL_VALIDATION"
        ]
        guard
            requiredMetricStages.isSubset(of: stageNames),
            stageNames.contains(where: { $0.hasPrefix("S04_PERCEPTION_BATCH_") }),
            modelCalls == remote.modelCalls,
            inputTokens == remote.inputTokens,
            outputTokens == remote.outputTokens,
            abs(estimatedCost - remote.estimatedCostUSD) < 0.000_001,
            metricRequestIDs == remote.requestIDs
        else {
            throw X02StagedClientError.invalidResult("The stage metrics do not reconcile with the X02 aggregate trace.")
        }

        let requiredStatusStages: Set<String> = [
            "S00_S02_INTAKE",
            "S04_OBSERVATION_LITE",
            "S03_S05_CONTINUITY_BOUNDARY",
            "S06_ROLE_ASSIGNMENT",
            "S07_CANDIDATE_GENERATION",
            "S08_S09_EDITORIAL_SET",
            "S10_MEDIA_EDITORIAL",
            "S11_GROUNDED_NARRATIVE",
            "S12_FINAL_VALIDATION",
            "S13_HQ_EXPORT"
        ]
        var statusNames = Set<String>()
        var stageStatuses: [DiaryStageStatus] = []
        for status in decisionTrace.stageStatuses {
            guard
                nonEmpty(status.stage),
                nonEmpty(status.status),
                statusNames.insert(status.stage).inserted,
                !status.reasonCodes.isEmpty,
                status.reasonCodes.allSatisfy(nonEmpty)
            else {
                throw X02StagedClientError.invalidResult("A decision-trace stage status is invalid or duplicated.")
            }
            if status.stage == "S13_HQ_EXPORT", status.status != "NOT_EXECUTED" {
                throw X02StagedClientError.invalidResult("S13 must remain explicitly not executed in X02 preview.")
            }
            stageStatuses.append(DiaryStageStatus(
                stage: status.stage,
                status: status.status,
                reasonCodes: status.reasonCodes
            ))
        }
        guard requiredStatusStages.isSubset(of: statusNames) else {
            throw X02StagedClientError.invalidResult("The decision trace is missing required staged ownership statuses.")
        }

        let counts = decisionTrace.counts
        let passedChapterCandidates = decisionTrace.chapterCandidates.filter { $0.validationStatus == "PASSED" }.count
        let passedAhaCandidates = decisionTrace.ahaCandidates.filter { $0.validationStatus == "PASSED" }.count
        guard
            counts.assetCount == context.manifestByID.count,
            counts.acceptedObservationCount == acceptedObservationCount,
            counts.fieldDegradedObservationCount == fieldDegradedObservationCount,
            counts.insufficientEvidenceObservationCount == insufficientEvidenceObservationCount,
            counts.failedObservationCount == failedObservationCount,
            acceptedObservationCount + insufficientEvidenceObservationCount + failedObservationCount == observationCount,
            counts.momentCount == momentCount,
            counts.chapterCandidateCount == passedChapterCandidates,
            counts.selectedChapterCountBeforeWriter == decisionTrace.chapterSetSelection.selectedCandidateIDs.count,
            counts.publishedPreviewChapterCount == chapterCount,
            counts.ahaCandidateCount == passedAhaCandidates,
            counts.selectedAhaCountBeforeWriter == decisionTrace.ahaSetSelection.selectedCandidateIDs.count,
            counts.publishedPreviewAhaCount == ahaCount,
            observationCount == context.manifestByID.count,
            counts.selectedChapterCountBeforeWriter >= chapterCount,
            counts.selectedAhaCountBeforeWriter >= ahaCount
        else {
            throw X02StagedClientError.invalidResult("The X02 decision counts do not reconcile with the admitted result.")
        }

        return DiaryStagedPreviewTrace(
            experiment: Self.experiment,
            executionMode: remote.executionMode,
            observationSemanticContractVersion: Self.observationSemanticContractVersion,
            observationSemanticContractSHA256: Self.observationSemanticContractSHA256,
            fieldDegradationContractVersion: Self.fieldDegradationContractVersion,
            fieldDegradationContractSHA256: Self.fieldDegradationContractSHA256,
            evaluationRunMode: remote.evaluationRunMode,
            crossRunSemanticCacheUsed: remote.crossRunSemanticCacheUsed,
            inputBundleVersion: remote.inputBundleVersion,
            evidenceProfileVersion: remote.evidenceProfileVersion,
            provider: remote.provider,
            model: remote.model,
            runID: remote.runID,
            requestID: remote.requestID,
            requestIDs: remote.requestIDs,
            modelCalls: remote.modelCalls,
            assetCount: remote.assetCount,
            evidenceFrameCount: remote.evidenceFrameCount,
            modelFrameCount: remote.modelFrameCount,
            uploadedBytes: remote.uploadedBytes,
            modelEvidenceBytes: remote.modelEvidenceBytes,
            originalsUploaded: remote.originalsUploaded,
            inputTokens: remote.inputTokens,
            outputTokens: remote.outputTokens,
            latencySeconds: remote.latencySeconds,
            estimatedCostUSD: remote.estimatedCostUSD,
            totalDurationMS: remote.totalDurationMS,
            stageMetricScope: remote.stageMetricScope,
            s13Status: remote.s13Status,
            stageMetrics: stageMetrics,
            stageStatuses: stageStatuses,
            decisionCounts: DiaryDecisionCounts(
                assetCount: counts.assetCount,
                acceptedObservationCount: counts.acceptedObservationCount,
                fieldDegradedObservationCount: counts.fieldDegradedObservationCount,
                insufficientEvidenceObservationCount: counts.insufficientEvidenceObservationCount,
                failedObservationCount: counts.failedObservationCount,
                momentCount: counts.momentCount,
                chapterCandidateCount: counts.chapterCandidateCount,
                selectedChapterCountBeforeWriter: counts.selectedChapterCountBeforeWriter,
                publishedPreviewChapterCount: counts.publishedPreviewChapterCount,
                ahaCandidateCount: counts.ahaCandidateCount,
                selectedAhaCountBeforeWriter: counts.selectedAhaCountBeforeWriter,
                publishedPreviewAhaCount: counts.publishedPreviewAhaCount
            ),
            decisionTraceSHA256: sha256(decisionTraceJSON),
            decisionTraceJSON: decisionTraceJSON,
            responseSHA256: responseSHA256
        )
    }

    private struct ExpectedPresentation {
        let assetID: UUID
        let sourceAssetID: String
        let frameID: String
        let mediaKind: String
        let windowIndex: Int
        let windowCount: Int
        let sampleRole: String
        let canonicalOffsetMS: Int
        let sourceTimestampMS: Int?
        let reasonCode: String
    }

    private struct ManifestContext {
        let rawByID: [UUID: RawAsset]
        let manifestByID: [UUID: AppLibraryBundleManifest.Asset]
        let presentedFrameIDsByAsset: [UUID: Set<String>]
        let presentations: [ExpectedPresentation]
        let uploadedBytes: Int
        let modelEvidenceBytes: Int
    }

    private func manifestContext(
        bundle: AppLibraryEvidenceBundle,
        rawAssets: [RawAsset]
    ) throws -> ManifestContext {
        guard
            bundle.manifest.bundleVersion == AppLibraryBundleManifest.version,
            bundle.manifest.researchOnly,
            bundle.manifest.normalization.temporalTransform == Self.phoneTestEvidenceProfileVersion,
            bundle.manifest.normalization.evidenceProfileVersion == Self.phoneTestEvidenceProfileVersion,
            bundle.manifest.session.localDay == bundle.day.rawValue,
            bundle.manifest.session.sessionID.lowercased() == bundle.id.uuidString.lowercased(),
            !bundle.manifest.assets.isEmpty
        else {
            throw X02StagedClientError.invalidEvidence("The bundle identity is inconsistent.")
        }
        var rawByID: [UUID: RawAsset] = [:]
        for raw in rawAssets {
            guard rawByID.updateValue(raw, forKey: raw.id) == nil else {
                throw X02StagedClientError.invalidEvidence("The submitted RawAsset list has duplicate IDs.")
            }
        }
        var manifestByID: [UUID: AppLibraryBundleManifest.Asset] = [:]
        var frameIDs = Set<String>()
        var presentedFrameIDsByAsset: [UUID: Set<String>] = [:]
        var presentations: [ExpectedPresentation] = []
        var uploadedBytes64: Int64 = 0
        var modelEvidenceBytes64: Int64 = 0
        let rootPath = bundle.directory.standardizedFileURL.path + "/"

        for asset in bundle.manifest.assets {
            guard
                let assetID = UUID(uuidString: asset.assetID),
                manifestByID.updateValue(asset, forKey: assetID) == nil,
                let raw = rawByID[assetID],
                raw.localDay == bundle.day,
                raw.kind.rawValue == asset.mediaKind,
                raw.contentSHA256.lowercased() == asset.originalSHA256.lowercased(),
                raw.fileSizeBytes == asset.originalBytes,
                asset.mediaSource == "PHONE_LIBRARY_DAY_TEST",
                asset.originalFileExtension.map(nonEmpty) == true,
                asset.source == RawAssetSource.photoLibraryTest.rawValue,
                !asset.originalIncluded,
                !asset.frames.isEmpty
            else {
                throw X02StagedClientError.invalidEvidence("The manifest and immutable RawAsset ledger disagree.")
            }
            let mediaKind = raw.kind
            let durationMS = asset.originalDurationMS
            let expectedPlan: [AppLibraryEvidenceSample]
            do {
                expectedPlan = try AppLibraryEvidenceBuilder.samplingPlan(
                    mediaKind: mediaKind,
                    durationMS: durationMS
                )
            } catch {
                throw X02StagedClientError.invalidEvidence("An Asset has no valid duration-aware Evidence plan.")
            }
            let expectedWindowCount = expectedPlan.first?.windowCount ?? 0
            let expectedProfile = mediaKind == .photo
                ? "PHOTO_SINGLE_FRAME"
                : expectedWindowCount == 1
                    ? "VIDEO_SINGLE_WINDOW_THREE"
                    : "VIDEO_MULTI_WINDOW_TWO_PER_WINDOW"
            guard
                asset.evidenceSamplingProfile == expectedProfile,
                asset.evidenceWindowCount == expectedWindowCount,
                asset.frames.count == expectedPlan.count,
                (mediaKind == .photo ? durationMS == nil : (durationMS ?? 0) > 0)
            else {
                throw X02StagedClientError.invalidEvidence("An Asset does not match the accepted duration-aware Evidence profile.")
            }

            var assetFrames: [AppLibraryBundleManifest.Frame] = []
            var sourceTimestamps: [Int] = []
            for (frameIndex, pair) in zip(asset.frames, expectedPlan).enumerated() {
                let (frame, expected) = pair
                guard
                    nonEmpty(frame.frameID),
                    frameIDs.insert(frame.frameID).inserted,
                    frame.windowIndex == expected.windowIndex,
                    frame.windowCount == expected.windowCount,
                    frame.sampleRole == expected.sampleRole,
                    frame.canonicalOffsetMS == expected.canonicalOffsetMS
                else {
                    throw X02StagedClientError.invalidEvidence("The manifest has an invalid, duplicate, or misordered Window/Frame record at index \(frameIndex).")
                }
                if mediaKind == .photo {
                    guard frame.sourceTimestampMS == nil else {
                        throw X02StagedClientError.invalidEvidence("A photo Frame unexpectedly has a source timestamp.")
                    }
                } else {
                    guard
                        let timestamp = frame.sourceTimestampMS,
                        timestamp >= 0,
                        timestamp <= (durationMS ?? -1)
                    else {
                        throw X02StagedClientError.invalidEvidence("A video Frame has an invalid source timestamp.")
                    }
                    sourceTimestamps.append(timestamp)
                }
                let frameURL = bundle.directory.appendingPathComponent(frame.relativePath).standardizedFileURL
                guard frameURL.path.hasPrefix(rootPath) else {
                    throw X02StagedClientError.unsafeFramePath(frame.relativePath)
                }
                guard FileManager.default.fileExists(atPath: frameURL.path) else {
                    throw X02StagedClientError.missingFrame(frame.relativePath)
                }
                let data = try Data(contentsOf: frameURL, options: .mappedIfSafe)
                let byteCount = frame.byteCount
                guard
                    byteCount > 0,
                    data.count == Int(byteCount),
                    sha256(data).lowercased() == frame.sha256.lowercased()
                else {
                    throw X02StagedClientError.invalidEvidence("Frame \(frame.frameID) bytes do not match the manifest.")
                }
                let uploaded = uploadedBytes64.addingReportingOverflow(byteCount)
                guard !uploaded.overflow else {
                    throw X02StagedClientError.invalidEvidence("The uploaded byte total overflowed.")
                }
                uploadedBytes64 = uploaded.partialValue
                assetFrames.append(frame)
            }
            if mediaKind == .video {
                guard
                    sourceTimestamps == sourceTimestamps.sorted(),
                    Set(sourceTimestamps).count == sourceTimestamps.count
                else {
                    throw X02StagedClientError.invalidEvidence("A video's Evidence timestamps are not unique chronology.")
                }
            }
            var selectedIDs = Set<String>()
            for frame in assetFrames {
                selectedIDs.insert(frame.frameID)
                let byteCount = frame.byteCount
                let modelBytes = modelEvidenceBytes64.addingReportingOverflow(byteCount)
                guard !modelBytes.overflow else {
                    throw X02StagedClientError.invalidEvidence("The model Evidence byte total overflowed.")
                }
                modelEvidenceBytes64 = modelBytes.partialValue
                presentations.append(ExpectedPresentation(
                    assetID: assetID,
                    sourceAssetID: asset.assetID,
                    frameID: frame.frameID,
                    mediaKind: asset.mediaKind,
                    windowIndex: frame.windowIndex ?? -1,
                    windowCount: frame.windowCount ?? -1,
                    sampleRole: frame.sampleRole ?? "",
                    canonicalOffsetMS: frame.canonicalOffsetMS,
                    sourceTimestampMS: frame.sourceTimestampMS,
                    reasonCode: asset.mediaKind == "PHOTO"
                        ? "PHOTO_SINGLE_MIDDLE_FRAME"
                        : "VIDEO_DURATION_AWARE_WINDOWS"
                ))
            }
            presentedFrameIDsByAsset[assetID] = selectedIDs
        }
        guard manifestByID.count == rawByID.count, Set(manifestByID.keys) == Set(rawByID.keys) else {
            throw X02StagedClientError.invalidEvidence("The submitted day is not an immutable exact Asset set.")
        }
        guard
            uploadedBytes64 <= Int64(Int.max),
            modelEvidenceBytes64 <= Int64(Int.max)
        else {
            throw X02StagedClientError.invalidEvidence("The Evidence byte total exceeds the App integer range.")
        }
        return ManifestContext(
            rawByID: rawByID,
            manifestByID: manifestByID,
            presentedFrameIDsByAsset: presentedFrameIDsByAsset,
            presentations: presentations,
            uploadedBytes: Int(uploadedBytes64),
            modelEvidenceBytes: Int(modelEvidenceBytes64)
        )
    }

    private func expectedMemorySupport(_ claims: [DiaryGroundedFact]) -> DiaryEvidenceSupportGrade {
        let grades = Set(claims.map(\.supportGrade))
        if grades == [.strong] { return .strong }
        if grades.contains(.weak) { return .limited }
        return .moderate
    }

    private func uniqueReferences(
        _ values: [String],
        field: String,
        allowEmpty: Bool = false
    ) throws -> Set<String> {
        guard
            (allowEmpty || !values.isEmpty),
            values.allSatisfy(nonEmpty),
            Set(values).count == values.count
        else {
            throw X02StagedClientError.invalidResult("\(field) is empty or contains duplicate/invalid references.")
        }
        return Set(values)
    }

    private func unitInterval(_ value: Double) -> Bool {
        value.isFinite && (0...1).contains(value)
    }

    private func nonNegativeFinite(_ value: Double) -> Bool {
        value.isFinite && value >= 0
    }

    private func nonEmpty(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func isFixtureProvider(_ value: String) -> Bool {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == "fixture" || normalized == "test" || normalized.contains("fixture")
    }

    private func timelineDate(_ value: String, belongsTo bundle: AppLibraryEvidenceBundle) -> Bool {
        guard let timeZone = TimeZone(identifier: bundle.manifest.session.timezone) else { return false }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) {
            return LocalDay(date: date, timeZone: timeZone) == bundle.day
        }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) {
            return LocalDay(date: date, timeZone: timeZone) == bundle.day
        }
        return value == bundle.day.rawValue
    }

    private func canonicalDecisionTrace(from responseData: Data) throws -> Data {
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: responseData)
        } catch {
            throw X02StagedClientError.invalidResult("The response is not valid JSON.")
        }
        guard
            let object = root as? [String: Any],
            let trace = object["decision_trace"],
            JSONSerialization.isValidJSONObject(trace),
            !containsEmbeddedImage(trace)
        else {
            throw X02StagedClientError.invalidResult("The decision trace is missing, invalid, or contains an embedded image payload.")
        }
        let data = try JSONSerialization.data(
            withJSONObject: trace,
            options: [.sortedKeys, .withoutEscapingSlashes]
        )
        guard data.count <= Self.maximumDecisionTraceBytes else {
            throw X02StagedClientError.invalidResult("The decision trace exceeds the durable App audit limit.")
        }
        return data
    }

    private func containsEmbeddedImage(_ value: Any) -> Bool {
        if let text = value as? String {
            let normalized = text.lowercased()
            return normalized.hasPrefix("data:image/") || normalized.contains(";base64,")
        }
        if let array = value as? [Any] {
            return array.contains(where: containsEmbeddedImage)
        }
        if let object = value as? [String: Any] {
            return object.contains { key, nested in
                let normalizedKey = key.lowercased()
                return normalizedKey == "image" || normalizedKey == "image_url" || containsEmbeddedImage(nested)
            }
        }
        return false
    }

    private func validatedBaseURL(_ input: URL) throws -> URL {
        guard var components = URLComponents(url: input, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              components.host != nil else {
            throw X02StagedClientError.invalidServerURL
        }
        #if DEBUG
        let debugLocalHost = ["localhost", "127.0.0.1", "::1"].contains(components.host?.lowercased() ?? "")
        guard scheme == "https" || (scheme == "http" && debugLocalHost) else {
            throw X02StagedClientError.insecureServerURL
        }
        #else
        guard scheme == "https" else { throw X02StagedClientError.insecureServerURL }
        #endif
        var path = components.path
        for suffix in [Self.previewPath, Self.sidecarPath, "/health"] where path.hasSuffix(suffix) {
            path.removeLast(suffix.count)
        }
        components.path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !components.path.isEmpty { components.path = "/" + components.path }
        components.query = nil
        components.fragment = nil
        guard let result = components.url else { throw X02StagedClientError.invalidServerURL }
        return result
    }

    private func authorize(_ request: inout URLRequest, token: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            request.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")
        }
    }

    private func httpResponse(_ response: URLResponse) throws -> HTTPURLResponse {
        guard let response = response as? HTTPURLResponse else {
            throw X02StagedClientError.invalidResult("The server did not return HTTP.")
        }
        return response
    }

    private func serverError(status: Int, data: Data) -> X02StagedClientError {
        let payload = try? decoder.decode(X02ErrorPayload.self, from: data)
        let fallback = String(data: data.prefix(1_000), encoding: .utf8) ?? "Unknown server error"
        return .server(status: status, message: payload?.message ?? payload?.error ?? fallback)
    }

    private func appendPart(
        name: String,
        filename: String,
        contentType: String,
        data: Data,
        boundary: String,
        to body: inout Data
    ) {
        append("--\(boundary)\r\n", to: &body)
        append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n", to: &body)
        append("Content-Type: \(contentType)\r\n\r\n", to: &body)
        body.append(data)
        append("\r\n", to: &body)
    }

    private func append(_ value: String, to data: inout Data) {
        data.append(value.data(using: .utf8) ?? Data())
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

private struct X02HealthPayload: Decodable {
    let status: String
    let schemaVersion: String
    let experiment: String
    let experimental: Bool
    let leaderboardEligible: Bool
    let productionReady: Bool
    let modelReady: Bool
    let provider: String
    let model: String
    let maximumAssets: Int
    let previewPath: String
    let runSidecarPath: String
    let observationSemanticContractVersion: String
    let observationSemanticContractSHA256: String
    let fieldDegradationContractVersion: String
    let fieldDegradationContractSHA256: String
    let evaluationRunMode: String
    let crossRunSemanticCacheUsed: Bool
    let appLibraryBundleVersion: String
    let phoneTestEvidenceProfileVersion: String
    let historicalX01: HistoricalX01
    let maximumSidecarBytes: Int
    let runAuditEnabled: Bool
    let failedRunAuditEnabled: Bool
    let granularObservationValidation: Bool
    let fieldLevelObservationDegradation: Bool
    let durationAwarePhoneTestEvidence: Bool
    let contractBasis: String
    let executionMode: String
    let pipelineVersion: String
    let stagedRealMediaPreviewImplemented: Bool
    let fullStagedPipelineImplemented: Bool
    let s13Executed: Bool

    enum CodingKeys: String, CodingKey {
        case status
        case schemaVersion
        case experiment
        case experimental
        case leaderboardEligible
        case productionReady
        case modelReady
        case provider
        case model
        case maximumAssets = "maxAssets"
        case previewPath
        case runSidecarPath
        case observationSemanticContractVersion
        case observationSemanticContractSHA256
        case fieldDegradationContractVersion
        case fieldDegradationContractSHA256
        case evaluationRunMode
        case crossRunSemanticCacheUsed
        case appLibraryBundleVersion
        case phoneTestEvidenceProfileVersion
        case historicalX01
        case maximumSidecarBytes = "maxSidecarBytes"
        case runAuditEnabled
        case failedRunAuditEnabled
        case granularObservationValidation
        case fieldLevelObservationDegradation
        case durationAwarePhoneTestEvidence
        case contractBasis
        case executionMode
        case pipelineVersion
        case stagedRealMediaPreviewImplemented
        case fullStagedPipelineImplemented
        case s13Executed
    }

    struct HistoricalX01: Decodable {
        let schemaVersion: String
        let previewPath: String
        let runSidecarPath: String
        let executionMode: String
    }
}

private struct X02ResultPayload: Decodable {
    let schemaVersion: String
    let experiment: String
    let experimental: Bool
    let leaderboardEligible: Bool
    let productionReady: Bool
    let observationSemanticContractVersion: String
    let observationSemanticContractSHA256: String
    let fieldDegradationContractVersion: String
    let fieldDegradationContractSHA256: String
    let evaluationRunMode: String
    let crossRunSemanticCacheUsed: Bool
    let sessionID: String
    let bundleManifestSHA256: String
    let outputMode: String
    let timelineDate: String
    let observations: [Observation]
    let moments: [Moment]
    let chapters: [Memory]
    let ahas: [Memory]
    let decisionTrace: DecisionTrace
    let trace: Trace

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case experiment
        case experimental
        case leaderboardEligible = "leaderboard_eligible"
        case productionReady = "production_ready"
        case observationSemanticContractVersion = "observation_semantic_contract_version"
        case observationSemanticContractSHA256 = "observation_semantic_contract_sha256"
        case fieldDegradationContractVersion = "field_degradation_contract_version"
        case fieldDegradationContractSHA256 = "field_degradation_contract_sha256"
        case evaluationRunMode = "evaluation_run_mode"
        case crossRunSemanticCacheUsed = "cross_run_semantic_cache_used"
        case sessionID = "session_id"
        case bundleManifestSHA256 = "bundle_manifest_sha256"
        case outputMode = "output_mode"
        case timelineDate = "timeline_date"
        case observations
        case moments
        case chapters
        case ahas
        case decisionTrace = "decision_trace"
        case trace
    }

    struct Fact: Decodable {
        let factID: String
        let text: String
        let evidenceFrameIDs: [String]
        let supportGrade: String

        enum CodingKeys: String, CodingKey {
            case factID = "fact_id"
            case text
            case evidenceFrameIDs = "evidence_frame_ids"
            case supportGrade = "support_grade"
        }
    }

    struct Observation: Decodable {
        let id: String
        let assetID: String
        let sourceAssetID: String
        let mediaKind: String
        let status: String
        let facts: [Fact]
        let settingCode: String
        let activityCode: String
        let episodeCode: String
        let subjectCodes: [String]
        let motifs: [String]
        let eventKind: String
        let eventSalience: String
        let qualityScore: Double
        let limitations: [String]
        let degradedFields: [Degradation]
        let evidenceFrameIDs: [String]

        enum CodingKeys: String, CodingKey {
            case id
            case assetID = "asset_id"
            case sourceAssetID = "source_asset_id"
            case mediaKind = "media_kind"
            case status
            case facts
            case settingCode = "setting_code"
            case activityCode = "activity_code"
            case episodeCode = "episode_code"
            case subjectCodes = "subject_codes"
            case motifs
            case eventKind = "event_kind"
            case eventSalience = "event_salience"
            case qualityScore = "quality_score"
            case limitations
            case degradedFields = "degraded_fields"
            case evidenceFrameIDs = "evidence_frame_ids"
        }
    }

    struct Degradation: Decodable {
        let jsonFieldPath: String
        let validationRuleID: String
        let action: String
        let originalValueSentinel: String

        enum CodingKeys: String, CodingKey {
            case jsonFieldPath = "json_field_path"
            case validationRuleID = "validation_rule_id"
            case action
            case originalValueSentinel = "original_value_sentinel"
        }
    }

    struct Moment: Decodable {
        let id: String
        let sequenceIndex: Int
        let observationIDs: [String]
        let assetIDs: [String]
        let sourceAssetIDs: [String]
        let episodeCodes: [String]
        let settingCodes: [String]
        let activityCodes: [String]
        let roles: [String]
        let timeLabel: String

        enum CodingKeys: String, CodingKey {
            case id
            case sequenceIndex = "sequence_index"
            case observationIDs = "observation_ids"
            case assetIDs = "asset_ids"
            case sourceAssetIDs = "source_asset_ids"
            case episodeCodes = "episode_codes"
            case settingCodes = "setting_codes"
            case activityCodes = "activity_codes"
            case roles
            case timeLabel = "time_label"
        }
    }

    struct SelectedMedia: Decodable {
        let assetID: String
        let sourceAssetID: String
        let observationID: String
        let role: String
        let mediaKind: String
        let previewFormat: String
        let evidenceFrameIDs: [String]
        let qualityScore: Double
        let motifs: [String]

        enum CodingKeys: String, CodingKey {
            case assetID = "asset_id"
            case sourceAssetID = "source_asset_id"
            case observationID = "observation_id"
            case role
            case mediaKind = "media_kind"
            case previewFormat = "preview_format"
            case evidenceFrameIDs = "evidence_frame_ids"
            case qualityScore = "quality_score"
            case motifs
        }
    }

    struct Memory: Decodable {
        let id: String
        let candidateID: String
        let title: String
        let timeLabel: String
        let story: String
        let tags: [String]
        let momentIDs: [String]
        let heroAssetID: String
        let selectedMedia: [SelectedMedia]
        let evidenceSupport: String
        let evidenceFrameIDs: [String]
        let claims: [Fact]
        let publicationStatus: String

        enum CodingKeys: String, CodingKey {
            case id
            case candidateID = "candidate_id"
            case title
            case timeLabel = "time_label"
            case story
            case tags
            case momentIDs = "moment_ids"
            case heroAssetID = "hero_asset_id"
            case selectedMedia = "selected_media"
            case evidenceSupport = "evidence_support"
            case evidenceFrameIDs = "evidence_frame_ids"
            case claims
            case publicationStatus = "publication_status"
        }
    }

    struct DecisionTrace: Decodable {
        let traceType: String
        let containsHiddenReasoning: Bool
        let scopeNote: String
        let stageStatuses: [StageStatus]
        let evidenceSelection: EvidenceSelection
        let observationCandidates: X02JSONValue
        let boundaryEdges: X02JSONValue
        let observationRoles: [ObservationRole]
        let chapterCandidates: [CandidateLedger]
        let ahaCandidates: [CandidateLedger]
        let chapterSetSelection: SetSelection
        let ahaSetSelection: SetSelection
        let s10ChapterMedia: X02JSONValue
        let s10AhaMedia: X02JSONValue
        let writerItems: X02JSONValue
        let blockedMemories: X02JSONValue
        let counts: Counts

        enum CodingKeys: String, CodingKey {
            case traceType = "trace_type"
            case containsHiddenReasoning = "contains_hidden_reasoning"
            case scopeNote = "scope_note"
            case stageStatuses = "stage_statuses"
            case evidenceSelection = "evidence_selection"
            case observationCandidates = "observation_candidates"
            case boundaryEdges = "boundary_edges"
            case observationRoles = "observation_roles"
            case chapterCandidates = "chapter_candidates"
            case ahaCandidates = "aha_candidates"
            case chapterSetSelection = "chapter_set_selection"
            case ahaSetSelection = "aha_set_selection"
            case s10ChapterMedia = "s10_chapter_media"
            case s10AhaMedia = "s10_aha_media"
            case writerItems = "writer_items"
            case blockedMemories = "blocked_memories"
            case counts
        }
    }

    struct StageStatus: Decodable {
        let stage: String
        let status: String
        let reasonCodes: [String]

        enum CodingKeys: String, CodingKey {
            case stage
            case status
            case reasonCodes = "reason_codes"
        }
    }

    struct EvidenceSelection: Decodable {
        let strategy: String
        let inputOrderBiasPrevention: Bool
        let selected: [EvidenceSelectionItem]

        enum CodingKeys: String, CodingKey {
            case strategy
            case inputOrderBiasPrevention = "input_order_bias_prevention"
            case selected
        }
    }

    struct EvidenceSelectionItem: Decodable {
        let selectionOrder: Int
        let sourceAssetID: String
        let assetID: String
        let frameID: String
        let mediaKind: String
        let windowIndex: Int
        let windowCount: Int
        let sampleRole: String
        let canonicalOffsetMS: Int
        let sourceTimestampMS: Int?
        let reasonCode: String

        enum CodingKeys: String, CodingKey {
            case selectionOrder = "selection_order"
            case sourceAssetID = "source_asset_id"
            case assetID = "asset_id"
            case frameID = "frame_id"
            case mediaKind = "media_kind"
            case windowIndex = "window_index"
            case windowCount = "window_count"
            case sampleRole = "sample_role"
            case canonicalOffsetMS = "canonical_offset_ms"
            case sourceTimestampMS = "source_timestamp_ms"
            case reasonCode = "reason_code"
        }
    }

    struct ObservationRole: Decodable {
        let observationID: String
        let sourceAssetID: String
        let role: String
        let reasonCode: String

        enum CodingKeys: String, CodingKey {
            case observationID = "observation_id"
            case sourceAssetID = "source_asset_id"
            case role
            case reasonCode = "reason_code"
        }
    }

    struct CandidateLedger: Decodable {
        let candidateID: String?
        let validationStatus: String
        let selectionStatus: String

        enum CodingKeys: String, CodingKey {
            case candidateID = "candidate_id"
            case validationStatus = "validation_status"
            case selectionStatus = "selection_status"
        }
    }

    struct SetSelection: Decodable {
        let selectedCandidateIDs: [String]

        enum CodingKeys: String, CodingKey {
            case selectedCandidateIDs = "selected_candidate_ids"
        }
    }

    struct Counts: Decodable {
        let assetCount: Int
        let acceptedObservationCount: Int
        let fieldDegradedObservationCount: Int
        let insufficientEvidenceObservationCount: Int
        let failedObservationCount: Int
        let momentCount: Int
        let chapterCandidateCount: Int
        let selectedChapterCountBeforeWriter: Int
        let publishedPreviewChapterCount: Int
        let ahaCandidateCount: Int
        let selectedAhaCountBeforeWriter: Int
        let publishedPreviewAhaCount: Int

        enum CodingKeys: String, CodingKey {
            case assetCount = "asset_count"
            case acceptedObservationCount = "accepted_observation_count"
            case fieldDegradedObservationCount = "field_degraded_observation_count"
            case insufficientEvidenceObservationCount = "insufficient_evidence_observation_count"
            case failedObservationCount = "failed_observation_count"
            case momentCount = "moment_count"
            case chapterCandidateCount = "chapter_candidate_count"
            case selectedChapterCountBeforeWriter = "selected_chapter_count_before_writer"
            case publishedPreviewChapterCount = "published_preview_chapter_count"
            case ahaCandidateCount = "aha_candidate_count"
            case selectedAhaCountBeforeWriter = "selected_aha_count_before_writer"
            case publishedPreviewAhaCount = "published_preview_aha_count"
        }
    }

    struct Trace: Decodable {
        let runID: String
        let pipelineVersion: String
        let executionMode: String
        let evaluationRunMode: String
        let crossRunSemanticCacheUsed: Bool
        let inputBundleVersion: String
        let evidenceProfileVersion: String
        let provider: String
        let model: String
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
        let stageMetrics: [StageMetric]
        let totalDurationMS: Double
        let stageMetricScope: String
        let s13Status: String

        enum CodingKeys: String, CodingKey {
            case runID = "run_id"
            case pipelineVersion = "pipeline_version"
            case executionMode = "execution_mode"
            case evaluationRunMode = "evaluation_run_mode"
            case crossRunSemanticCacheUsed = "cross_run_semantic_cache_used"
            case inputBundleVersion = "input_bundle_version"
            case evidenceProfileVersion = "evidence_profile_version"
            case provider
            case model
            case requestID = "request_id"
            case requestIDs = "request_ids"
            case modelCalls = "model_calls"
            case assetCount = "asset_count"
            case evidenceFrameCount = "evidence_frame_count"
            case modelFrameCount = "model_frame_count"
            case uploadedBytes = "uploaded_bytes"
            case modelEvidenceBytes = "model_evidence_bytes"
            case originalsUploaded = "originals_uploaded"
            case inputTokens = "input_tokens"
            case outputTokens = "output_tokens"
            case latencySeconds = "latency_seconds"
            case estimatedCostUSD = "estimated_cost_usd"
            case stageMetrics = "stage_metrics"
            case totalDurationMS = "total_duration_ms"
            case stageMetricScope = "stage_metric_scope"
            case s13Status = "s13_status"
        }
    }

    struct StageMetric: Decodable {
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

        enum CodingKeys: String, CodingKey {
            case stage
            case durationMS = "duration_ms"
            case modelCalls = "model_calls"
            case inputTokens = "input_tokens"
            case outputTokens = "output_tokens"
            case estimatedCostUSD = "estimated_cost_usd"
            case provider
            case model
            case requestID = "request_id"
            case modelFrameCount = "model_frame_count"
            case pricingBasis = "pricing_basis"
        }
    }
}

private enum X02JSONValue: Decodable {
    case object([String: X02JSONValue])
    case array([X02JSONValue])
    case string(String)
    case integer(Int)
    case number(Double)
    case bool(Bool)
    case null

    var isNonEmptyArray: Bool {
        guard case let .array(values) = self else { return false }
        return !values.isEmpty
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: X02JSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([X02JSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.typeMismatch(
                X02JSONValue.self,
                .init(codingPath: decoder.codingPath, debugDescription: "Unsupported JSON value")
            )
        }
    }
}

private struct X02ErrorPayload: Decodable {
    let error: String?
    let message: String?
}
