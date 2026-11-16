import CryptoKit
import Foundation

struct X01ServerConfiguration: Equatable, Sendable {
    let serverURL: URL
    let bearerToken: String
}

struct X01HealthStatus: Equatable, Sendable {
    let provider: String
    let model: String
    let maximumAssets: Int
    let modelReady: Bool

    var summary: String {
        modelReady
            ? "Ready · \(provider) / \(model) · up to \(maximumAssets) items"
            : "Server reached, but the model is not ready"
    }
}

enum X01ResearchClientError: LocalizedError {
    case invalidServerURL
    case insecureServerURL
    case unexpectedHealthContract
    case modelNotReady
    case assetLimit(limit: Int, actual: Int)
    case unsafeFramePath(String)
    case missingFrame(String)
    case uploadTooLarge(Int)
    case server(status: Int, message: String)
    case invalidResult(String)

    var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return "Enter the root URL of an X01 research server."
        case .insecureServerURL:
            return "A device-visible X01 server must use HTTPS."
        case .unexpectedHealthContract:
            return "The server does not expose the expected Diary One X01 contract."
        case .modelNotReady:
            return "The X01 server is reachable, but its model adapter is not ready."
        case let .assetLimit(limit, actual):
            return "This X01 server accepts up to \(limit) items; this day contains \(actual). Use the local interaction preview or import a smaller research day."
        case let .unsafeFramePath(path):
            return "The evidence bundle contains an unsafe frame path: \(path)."
        case let .missingFrame(path):
            return "An evidence frame is missing: \(path)."
        case let .uploadTooLarge(bytes):
            return "The research upload is too large (\(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)))."
        case let .server(status, message):
            return "X01 returned \(status): \(message)"
        case let .invalidResult(message):
            return "X01 returned a result that Diary One rejected: \(message)"
        }
    }
}

actor X01ResearchPipelineClient {
    static let schemaVersion = "DIARY_ONE_X01_PREVIEW_V01"
    static let experiment = "X01_DIARY_RESEARCH_PREVIEW"
    static let pipelineVersion = "X01_DIARY_RESEARCH_PREVIEW_V01"
    static let maximumRequestBytes = 128 * 1_024 * 1_024
    static let maximumChapters = 4
    static let maximumAhas = 3
    static let chapterConfidenceThreshold = 0.76
    static let ahaConfidenceThreshold = 0.84

    private let session: URLSession
    private let decoder: JSONDecoder

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 300
        configuration.timeoutIntervalForResource = 360
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        self.session = URLSession(configuration: configuration)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .useDefaultKeys
        self.decoder = decoder
    }

    func health(configuration: X01ServerConfiguration) async throws -> X01HealthStatus {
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

    func admitHealthResponse(_ data: Data) throws -> X01HealthStatus {
        let payload: HealthPayload
        do {
            payload = try decoder.decode(HealthPayload.self, from: data)
        } catch {
            throw X01ResearchClientError.unexpectedHealthContract
        }
        guard
            payload.status == "ok",
            payload.schemaVersion == Self.schemaVersion,
            payload.experiment == Self.experiment,
            payload.experimental,
            !payload.leaderboardEligible,
            payload.maximumAssets > 0,
            !payload.provider.isEmpty,
            !payload.model.isEmpty
        else {
            throw X01ResearchClientError.unexpectedHealthContract
        }
        return X01HealthStatus(
            provider: payload.provider,
            model: payload.model,
            maximumAssets: payload.maximumAssets,
            modelReady: payload.modelReady
        )
    }

    func process(
        bundle: AppLibraryEvidenceBundle,
        rawAssets: [RawAsset],
        configuration: X01ServerConfiguration,
        verifiedHealth: X01HealthStatus
    ) async throws -> DiaryDayResult {
        guard verifiedHealth.modelReady else { throw X01ResearchClientError.modelNotReady }
        guard bundle.manifest.assets.count <= verifiedHealth.maximumAssets else {
            throw X01ResearchClientError.assetLimit(
                limit: verifiedHealth.maximumAssets,
                actual: bundle.manifest.assets.count
            )
        }

        let baseURL = try validatedBaseURL(configuration.serverURL)
        let boundary = "DiaryOneBoundary-\(UUID().uuidString)"
        let manifestData = try Data(contentsOf: bundle.manifestURL)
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
                    throw X01ResearchClientError.unsafeFramePath(frame.relativePath)
                }
                guard FileManager.default.fileExists(atPath: frameURL.path) else {
                    throw X01ResearchClientError.missingFrame(frame.relativePath)
                }
                appendPart(
                    name: frame.frameID,
                    filename: frameURL.lastPathComponent,
                    contentType: "image/jpeg",
                    data: try Data(contentsOf: frameURL, options: .mappedIfSafe),
                    boundary: boundary,
                    to: &body
                )
                guard body.count <= Self.maximumRequestBytes else {
                    throw X01ResearchClientError.uploadTooLarge(body.count)
                }
            }
        }
        append("--\(boundary)--\r\n", to: &body)

        var request = URLRequest(url: baseURL.appendingPathComponent("x01/v0.1/preview"))
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        authorize(&request, token: configuration.bearerToken)
        let (data, response) = try await session.upload(for: request, from: body)
        let http = try httpResponse(response)
        guard 200..<300 ~= http.statusCode else {
            throw serverError(status: http.statusCode, data: data)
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
        verifiedHealth: X01HealthStatus
    ) throws -> DiaryDayResult {
        let payload: ResultPayload
        do {
            payload = try decoder.decode(ResultPayload.self, from: data)
        } catch {
            throw X01ResearchClientError.invalidResult("The response JSON does not match X01 V01.")
        }
        let manifestData = try Data(contentsOf: bundle.manifestURL)
        return try admittedResult(
            payload,
            bundle: bundle,
            rawAssets: rawAssets,
            verifiedHealth: verifiedHealth,
            expectedManifestHash: sha256(manifestData),
            responseSHA256: sha256(data)
        )
    }

    private func admittedResult(
        _ payload: ResultPayload,
        bundle: AppLibraryEvidenceBundle,
        rawAssets: [RawAsset],
        verifiedHealth: X01HealthStatus,
        expectedManifestHash: String,
        responseSHA256: String
    ) throws -> DiaryDayResult {
        guard payload.schemaVersion == Self.schemaVersion else {
            throw X01ResearchClientError.invalidResult("The schema version changed.")
        }
        guard payload.experiment == Self.experiment else {
            throw X01ResearchClientError.invalidResult("The response is not the accepted X01 experiment.")
        }
        guard payload.experimental, !payload.leaderboardEligible else {
            throw X01ResearchClientError.invalidResult("Research safety flags are missing.")
        }
        guard
            bundle.manifest.bundleVersion == AppLibraryBundleManifest.version,
            bundle.manifest.researchOnly,
            bundle.manifest.session.localDay == bundle.day.rawValue,
            bundle.manifest.session.sessionID.lowercased() == bundle.id.uuidString.lowercased()
        else {
            throw X01ResearchClientError.invalidResult("The submitted Evidence bundle identity is inconsistent.")
        }
        guard payload.sessionID.lowercased() == bundle.id.uuidString.lowercased() else {
            throw X01ResearchClientError.invalidResult("The result belongs to another evidence session.")
        }
        guard payload.bundleManifestSHA256.lowercased() == expectedManifestHash.lowercased() else {
            throw X01ResearchClientError.invalidResult("The result references different evidence bytes.")
        }
        guard timelineDate(payload.timelineDate, belongsTo: bundle) else {
            throw X01ResearchClientError.invalidResult("The result timeline belongs to another local day.")
        }
        guard verifiedHealth.modelReady else {
            throw X01ResearchClientError.modelNotReady
        }
        guard bundle.manifest.assets.count <= verifiedHealth.maximumAssets else {
            throw X01ResearchClientError.assetLimit(
                limit: verifiedHealth.maximumAssets,
                actual: bundle.manifest.assets.count
            )
        }

        var rawByID: [UUID: RawAsset] = [:]
        for raw in rawAssets {
            guard rawByID.updateValue(raw, forKey: raw.id) == nil else {
                throw X01ResearchClientError.invalidResult("The submitted RawAsset set contains duplicate IDs.")
            }
        }

        var manifestAssetIDs = Set<UUID>()
        var frameOwnerByID: [String: UUID] = [:]
        var expectedUploadedBytes: Int64 = 0
        for asset in bundle.manifest.assets {
            guard
                let assetID = UUID(uuidString: asset.assetID),
                manifestAssetIDs.insert(assetID).inserted,
                let raw = rawByID[assetID],
                raw.localDay == bundle.day
            else {
                throw X01ResearchClientError.invalidResult("The Evidence manifest and RawAsset ledger disagree.")
            }
            for frame in asset.frames {
                guard
                    !frame.frameID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    frame.byteCount > 0,
                    frameOwnerByID.updateValue(assetID, forKey: frame.frameID) == nil
                else {
                    throw X01ResearchClientError.invalidResult("The Evidence manifest contains duplicate or invalid frame records.")
                }
                let addition = expectedUploadedBytes.addingReportingOverflow(frame.byteCount)
                guard !addition.overflow else {
                    throw X01ResearchClientError.invalidResult("The Evidence byte count overflowed.")
                }
                expectedUploadedBytes = addition.partialValue
            }
        }
        guard manifestAssetIDs == Set(rawByID.keys), !manifestAssetIDs.isEmpty else {
            throw X01ResearchClientError.invalidResult("The submitted day is not an immutable exact asset set.")
        }

        var observationIDs = Set<String>()
        var observedAssetIDs = Set<UUID>()
        var observations: [DiaryResearchObservation] = []
        for remote in payload.observations {
            guard
                !remote.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                observationIDs.insert(remote.id).inserted,
                let assetID = UUID(uuidString: remote.assetID),
                manifestAssetIDs.contains(assetID),
                observedAssetIDs.insert(assetID).inserted
            else {
                throw X01ResearchClientError.invalidResult("An Observation has an unknown or duplicate identity.")
            }
            let frameIDs = try uniqueNonEmpty(remote.evidenceFrameIDs, field: "Observation Evidence")
            guard frameIDs.allSatisfy({ frameOwnerByID[$0] == assetID }) else {
                throw X01ResearchClientError.invalidResult("An Observation cites Evidence owned by another asset.")
            }
            guard
                !remote.observedFacts.isEmpty,
                remote.observedFacts.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
                unitInterval(remote.confidence)
            else {
                throw X01ResearchClientError.invalidResult("An Observation contains invalid facts or confidence.")
            }
            observations.append(
                DiaryResearchObservation(
                    id: remote.id,
                    rawAssetID: assetID,
                    evidenceFrameIDs: remote.evidenceFrameIDs,
                    observedFacts: remote.observedFacts,
                    uncertainty: remote.uncertainty,
                    confidence: remote.confidence
                )
            )
        }
        guard observedAssetIDs == manifestAssetIDs else {
            throw X01ResearchClientError.invalidResult("X01 did not return exactly one Observation per submitted asset.")
        }

        var moments: [DiaryMoment] = []
        var momentIDByAsset: [UUID: String] = [:]
        var assetIDByMoment: [String: UUID] = [:]
        for remote in payload.moments {
            guard
                UUID(uuidString: remote.id) != nil,
                assetIDByMoment[remote.id] == nil,
                let assetID = UUID(uuidString: remote.assetID),
                let raw = rawByID[assetID]
            else {
                throw X01ResearchClientError.invalidResult("A moment references an unknown source asset.")
            }
            guard momentIDByAsset[assetID] == nil else {
                throw X01ResearchClientError.invalidResult("More than one moment references the same source asset.")
            }
            let frameIDs = try uniqueNonEmpty(remote.evidenceFrameIDs, field: "Moment Evidence")
            guard
                frameIDs.allSatisfy({ frameOwnerByID[$0] == assetID }),
                !remote.timeLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                unitInterval(remote.confidence)
            else {
                throw X01ResearchClientError.invalidResult("A moment contains invalid Evidence, time, or confidence.")
            }
            momentIDByAsset[assetID] = remote.id
            assetIDByMoment[remote.id] = assetID
            moments.append(
                DiaryMoment(
                    id: remote.id,
                    rawAssetID: assetID,
                    mediaKind: raw.kind == .video ? .video5s : .photo,
                    mediaReference: raw.relativeMediaPath,
                    capturedAt: raw.capturedAt,
                    caption: remote.caption,
                    confidence: remote.confidence,
                    evidenceFrameIDs: remote.evidenceFrameIDs
                )
            )
        }
        let knownMomentIDs = Set(moments.map(\.id))

        guard payload.chapters.count <= Self.maximumChapters, payload.ahas.count <= Self.maximumAhas else {
            throw X01ResearchClientError.invalidResult("X01 returned too many Chapters or Ahas.")
        }
        var editorialIDs = Set<String>()
        var chapterMomentIDs = Set<String>()
        var admittedClaimCount = 0
        var chapters: [DiaryChapter] = []
        for remote in payload.chapters {
            guard editorialIDs.insert(remote.id).inserted else {
                throw X01ResearchClientError.invalidResult("X01 returned duplicate editorial IDs.")
            }
            let validated = try validateCandidate(
                remote,
                kind: "Chapter",
                confidenceThreshold: Self.chapterConfidenceThreshold,
                knownMomentIDs: knownMomentIDs,
                assetIDByMoment: assetIDByMoment,
                momentIDByAsset: momentIDByAsset,
                rawByID: rawByID,
                frameOwnerByID: frameOwnerByID
            )
            guard chapterMomentIDs.isDisjoint(with: validated.momentIDs) else {
                throw X01ResearchClientError.invalidResult("Selected Chapters overlap the same source moment.")
            }
            chapterMomentIDs.formUnion(validated.momentIDs)
            admittedClaimCount += validated.claims.count
            chapters.append(DiaryChapter(
                id: remote.id,
                title: remote.title,
                story: remote.story,
                timeLabel: remote.timeLabel,
                tagIDs: remote.tags,
                momentIDs: remote.momentIDs,
                heroMomentID: validated.heroMomentID,
                userNote: nil,
                confidence: remote.confidence,
                evidenceFrameIDs: remote.evidenceFrameIDs,
                claims: validated.claims
            ))
        }

        var ahas: [DiaryAha] = []
        for remote in payload.ahas {
            guard editorialIDs.insert(remote.id).inserted else {
                throw X01ResearchClientError.invalidResult("X01 returned duplicate editorial IDs.")
            }
            let validated = try validateCandidate(
                remote,
                kind: "Aha",
                confidenceThreshold: Self.ahaConfidenceThreshold,
                knownMomentIDs: knownMomentIDs,
                assetIDByMoment: assetIDByMoment,
                momentIDByAsset: momentIDByAsset,
                rawByID: rawByID,
                frameOwnerByID: frameOwnerByID
            )
            guard validated.momentIDs.count <= 3 else {
                throw X01ResearchClientError.invalidResult("An Aha exceeds the bounded Evidence window.")
            }
            guard
                let heroAssetID = UUID(uuidString: remote.heroAssetID),
                rawByID[heroAssetID]?.kind == .photo
            else {
                throw X01ResearchClientError.invalidResult("The current X01 Aha hero must be a photo.")
            }
            admittedClaimCount += validated.claims.count
            ahas.append(DiaryAha(
                id: remote.id,
                momentLine: remote.story,
                timeLabel: remote.timeLabel,
                tagIDs: remote.tags,
                heroMomentID: validated.heroMomentID,
                title: remote.title,
                momentIDs: remote.momentIDs,
                confidence: remote.confidence,
                evidenceFrameIDs: remote.evidenceFrameIDs,
                claims: validated.claims
            ))
        }

        let state: DiaryDayState
        switch payload.outputMode {
        case "CHAPTER_DAY":
            guard !chapters.isEmpty else {
                throw X01ResearchClientError.invalidResult("A Chapter Day must contain at least one Chapter.")
            }
            state = .chapterDay
        case "HIGHLIGHT_DAY":
            guard chapters.isEmpty, ahas.count == 1 else {
                throw X01ResearchClientError.invalidResult("A Highlight Day must contain exactly one Aha and no Chapters.")
            }
            state = .highlightDay
        case "EMPTY_DAY":
            guard chapters.isEmpty, ahas.isEmpty else {
                throw X01ResearchClientError.invalidResult("An Empty Day cannot contain Chapters or Ahas.")
            }
            state = .emptyDay
        default:
            throw X01ResearchClientError.invalidResult("The output mode is unknown.")
        }

        guard
            payload.trace.pipelineVersion == Self.pipelineVersion,
            !payload.trace.provider.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !payload.trace.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !payload.trace.requestID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            payload.trace.provider == verifiedHealth.provider,
            payload.trace.model == verifiedHealth.model,
            payload.trace.provider.lowercased() != "fixture",
            payload.trace.modelCalls > 0,
            payload.trace.assetCount == manifestAssetIDs.count,
            payload.trace.evidenceFrameCount == frameOwnerByID.count,
            payload.trace.modelFrameCount > 0,
            payload.trace.modelFrameCount <= payload.trace.evidenceFrameCount,
            payload.trace.uploadedBytes >= 0,
            Int64(payload.trace.uploadedBytes) == expectedUploadedBytes,
            payload.trace.originalsUploaded == 0,
            payload.trace.inputTokens >= 0,
            payload.trace.outputTokens >= 0,
            nonNegativeFinite(payload.trace.latencySeconds),
            nonNegativeFinite(payload.trace.estimatedCostUSD),
            ["USD", "CNY"].contains(payload.trace.pricing.currency),
            nonNegativeFinite(payload.trace.pricing.inputRatePerMillion),
            nonNegativeFinite(payload.trace.pricing.outputRatePerMillion),
            payload.trace.pricing.nativeCurrencyPerUSD.isFinite,
            payload.trace.pricing.nativeCurrencyPerUSD > 0,
            nonNegativeFinite(payload.trace.pricing.estimatedCostNative),
            !payload.trace.pricing.basis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw X01ResearchClientError.invalidResult("The X01 trace failed App-side admission.")
        }

        let trace = DiaryResearchTrace(
            experiment: payload.experiment,
            provider: payload.trace.provider,
            model: payload.trace.model,
            requestID: payload.trace.requestID,
            modelCalls: payload.trace.modelCalls,
            assetCount: payload.trace.assetCount,
            evidenceFrameCount: payload.trace.evidenceFrameCount,
            modelFrameCount: payload.trace.modelFrameCount,
            uploadedBytes: payload.trace.uploadedBytes,
            originalsUploaded: payload.trace.originalsUploaded,
            inputTokens: payload.trace.inputTokens,
            outputTokens: payload.trace.outputTokens,
            latencySeconds: payload.trace.latencySeconds,
            estimatedCostUSD: payload.trace.estimatedCostUSD,
            pricingCurrency: payload.trace.pricing.currency,
            inputRatePerMillion: payload.trace.pricing.inputRatePerMillion,
            outputRatePerMillion: payload.trace.pricing.outputRatePerMillion,
            nativeCurrencyPerUSD: payload.trace.pricing.nativeCurrencyPerUSD,
            estimatedCostNative: payload.trace.pricing.estimatedCostNative,
            pricingBasis: payload.trace.pricing.basis,
            responseSHA256: responseSHA256,
            observationCount: observations.count,
            admittedClaimCount: admittedClaimCount
        )

        return DiaryDayResult(
            id: "x01-\(payload.trace.requestID)-\(responseSHA256.prefix(12))",
            day: bundle.day,
            revisionID: responseSHA256,
            pipelineVersion: payload.trace.pipelineVersion,
            state: state,
            moments: moments.sorted { $0.capturedAt < $1.capturedAt },
            chapters: chapters,
            ahas: ahas,
            acceptedAt: Date(),
            researchObservations: observations,
            researchTrace: trace
        )
    }

    private struct ValidatedCandidate {
        let heroMomentID: String
        let momentIDs: Set<String>
        let claims: [DiaryEvidenceClaim]
    }

    private func validateCandidate(
        _ remote: ResultPayload.Candidate,
        kind: String,
        confidenceThreshold: Double,
        knownMomentIDs: Set<String>,
        assetIDByMoment: [String: UUID],
        momentIDByAsset: [UUID: String],
        rawByID: [UUID: RawAsset],
        frameOwnerByID: [String: UUID]
    ) throws -> ValidatedCandidate {
        guard UUID(uuidString: remote.id) != nil else {
            throw X01ResearchClientError.invalidResult("A \(kind) has an invalid ID.")
        }
        guard
            !remote.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            remote.title.count <= 100,
            !remote.story.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            remote.story.count <= 700,
            !remote.timeLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            remote.timeLabel.count <= 80,
            unitInterval(remote.confidence),
            remote.confidence >= confidenceThreshold
        else {
            throw X01ResearchClientError.invalidResult("A \(kind) failed text or confidence gates.")
        }

        let momentIDs = try uniqueNonEmpty(remote.momentIDs, field: "\(kind) moments")
        guard momentIDs.isSubset(of: knownMomentIDs) else {
            throw X01ResearchClientError.invalidResult("A \(kind) references an unknown moment.")
        }
        let candidateAssetIDs = Set(momentIDs.compactMap { assetIDByMoment[$0] })
        guard candidateAssetIDs.count == momentIDs.count else {
            throw X01ResearchClientError.invalidResult("A \(kind) moment could not be resolved to Evidence.")
        }
        guard
            let heroAssetID = UUID(uuidString: remote.heroAssetID),
            rawByID[heroAssetID] != nil,
            candidateAssetIDs.contains(heroAssetID),
            let heroMomentID = momentIDByAsset[heroAssetID],
            momentIDs.contains(heroMomentID)
        else {
            throw X01ResearchClientError.invalidResult("A \(kind) contains an unknown hero.")
        }

        guard remote.tags.count <= 4 else {
            throw X01ResearchClientError.invalidResult("A \(kind) contains too many tags.")
        }
        let tagSet = Set(remote.tags)
        guard
            tagSet.count == remote.tags.count,
            remote.tags.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        else {
            throw X01ResearchClientError.invalidResult("A \(kind) contains invalid tags.")
        }

        let candidateFrameIDs = try uniqueNonEmpty(remote.evidenceFrameIDs, field: "\(kind) Evidence")
        guard candidateFrameIDs.allSatisfy({
            guard let owner = frameOwnerByID[$0] else { return false }
            return candidateAssetIDs.contains(owner)
        }) else {
            throw X01ResearchClientError.invalidResult("A \(kind) cites Evidence outside its moments.")
        }

        guard !remote.claims.isEmpty else {
            throw X01ResearchClientError.invalidResult("A \(kind) has no grounded claims.")
        }
        let claims = try remote.claims.map { remoteClaim -> DiaryEvidenceClaim in
            let text = remoteClaim.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.count <= 300 else {
                throw X01ResearchClientError.invalidResult("A \(kind) claim has invalid text.")
            }
            guard let type = DiaryEvidenceClaimType(rawValue: remoteClaim.claimType) else {
                throw X01ResearchClientError.invalidResult("A \(kind) claim has an unknown type.")
            }
            let claimFrames = try uniqueNonEmpty(
                remoteClaim.evidenceFrameIDs,
                field: "\(kind) claim Evidence"
            )
            guard claimFrames.isSubset(of: candidateFrameIDs) else {
                throw X01ResearchClientError.invalidResult("A \(kind) claim cites Evidence outside its candidate.")
            }
            return DiaryEvidenceClaim(
                text: text,
                type: type,
                evidenceFrameIDs: remoteClaim.evidenceFrameIDs
            )
        }
        return ValidatedCandidate(
            heroMomentID: heroMomentID,
            momentIDs: momentIDs,
            claims: claims
        )
    }

    private func uniqueNonEmpty(_ values: [String], field: String) throws -> Set<String> {
        guard
            !values.isEmpty,
            values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        else {
            throw X01ResearchClientError.invalidResult("\(field) must be non-empty.")
        }
        let unique = Set(values)
        guard unique.count == values.count else {
            throw X01ResearchClientError.invalidResult("\(field) contains duplicate references.")
        }
        return unique
    }

    private func unitInterval(_ value: Double) -> Bool {
        value.isFinite && (0...1).contains(value)
    }

    private func nonNegativeFinite(_ value: Double) -> Bool {
        value.isFinite && value >= 0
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

    private func validatedBaseURL(_ input: URL) throws -> URL {
        guard var components = URLComponents(url: input, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              components.host != nil else {
            throw X01ResearchClientError.invalidServerURL
        }
        #if DEBUG
        let debugLocalHost = ["localhost", "127.0.0.1", "::1"].contains(components.host?.lowercased() ?? "")
        guard scheme == "https" || (scheme == "http" && debugLocalHost) else {
            throw X01ResearchClientError.insecureServerURL
        }
        #else
        guard scheme == "https" else { throw X01ResearchClientError.insecureServerURL }
        #endif
        var path = components.path
        for suffix in ["/x01/v0.1/preview", "/health"] where path.hasSuffix(suffix) {
            path.removeLast(suffix.count)
        }
        components.path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !components.path.isEmpty { components.path = "/" + components.path }
        components.query = nil
        components.fragment = nil
        guard let result = components.url else { throw X01ResearchClientError.invalidServerURL }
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
            throw X01ResearchClientError.invalidResult("The server did not return HTTP.")
        }
        return response
    }

    private func serverError(status: Int, data: Data) -> X01ResearchClientError {
        let payload = try? decoder.decode(ErrorPayload.self, from: data)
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

private struct HealthPayload: Decodable {
    let status: String
    let schemaVersion: String
    let experiment: String
    let experimental: Bool
    let leaderboardEligible: Bool
    let modelReady: Bool
    let provider: String
    let model: String
    let maximumAssets: Int

    enum CodingKeys: String, CodingKey {
        case status
        case schemaVersion
        case experiment
        case experimental
        case leaderboardEligible
        case modelReady
        case provider
        case model
        case maximumAssets = "maxAssets"
    }
}

private struct ResultPayload: Decodable {
    let schemaVersion: String
    let experiment: String
    let experimental: Bool
    let leaderboardEligible: Bool
    let sessionID: String
    let bundleManifestSHA256: String
    let outputMode: String
    let timelineDate: String
    let observations: [Observation]
    let moments: [Moment]
    let chapters: [Candidate]
    let ahas: [Candidate]
    let trace: Trace

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case experiment
        case experimental
        case leaderboardEligible = "leaderboard_eligible"
        case sessionID = "session_id"
        case bundleManifestSHA256 = "bundle_manifest_sha256"
        case outputMode = "output_mode"
        case timelineDate = "timeline_date"
        case observations
        case moments
        case chapters
        case ahas
        case trace
    }

    struct Observation: Decodable {
        let id: String
        let assetID: String
        let evidenceFrameIDs: [String]
        let observedFacts: [String]
        let uncertainty: String
        let confidence: Double

        enum CodingKeys: String, CodingKey {
            case id
            case assetID = "asset_id"
            case evidenceFrameIDs = "evidence_frame_ids"
            case observedFacts = "observed_facts"
            case uncertainty
            case confidence
        }
    }

    struct Moment: Decodable {
        let id: String
        let assetID: String
        let timeLabel: String
        let caption: String?
        let confidence: Double
        let evidenceFrameIDs: [String]

        enum CodingKeys: String, CodingKey {
            case id
            case assetID = "asset_id"
            case timeLabel = "time_label"
            case caption
            case confidence
            case evidenceFrameIDs = "evidence_frame_ids"
        }
    }

    struct Candidate: Decodable {
        let id: String
        let title: String
        let timeLabel: String
        let story: String
        let tags: [String]
        let momentIDs: [String]
        let heroAssetID: String
        let confidence: Double
        let evidenceFrameIDs: [String]
        let claims: [Claim]

        enum CodingKeys: String, CodingKey {
            case id
            case title
            case timeLabel = "time_label"
            case story
            case tags
            case momentIDs = "moment_ids"
            case heroAssetID = "hero_asset_id"
            case confidence
            case evidenceFrameIDs = "evidence_frame_ids"
            case claims
        }
    }

    struct Claim: Decodable {
        let text: String
        let claimType: String
        let evidenceFrameIDs: [String]

        enum CodingKeys: String, CodingKey {
            case text
            case claimType = "claim_type"
            case evidenceFrameIDs = "evidence_frame_ids"
        }
    }

    struct Trace: Decodable {
        let pipelineVersion: String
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
        let pricing: Pricing

        enum CodingKeys: String, CodingKey {
            case pipelineVersion = "pipeline_version"
            case provider
            case model
            case requestID = "request_id"
            case modelCalls = "model_calls"
            case assetCount = "asset_count"
            case evidenceFrameCount = "evidence_frame_count"
            case modelFrameCount = "model_frame_count"
            case uploadedBytes = "uploaded_bytes"
            case originalsUploaded = "originals_uploaded"
            case inputTokens = "input_tokens"
            case outputTokens = "output_tokens"
            case latencySeconds = "latency_seconds"
            case estimatedCostUSD = "estimated_cost_usd"
            case pricing
        }
    }

    struct Pricing: Decodable {
        let currency: String
        let inputRatePerMillion: Double
        let outputRatePerMillion: Double
        let nativeCurrencyPerUSD: Double
        let estimatedCostNative: Double
        let basis: String

        enum CodingKeys: String, CodingKey {
            case currency
            case inputRatePerMillion = "input_rate_per_million"
            case outputRatePerMillion = "output_rate_per_million"
            case nativeCurrencyPerUSD = "native_currency_per_usd"
            case estimatedCostNative = "estimated_cost_native"
            case basis
        }
    }
}

private struct ErrorPayload: Decodable {
    let error: String?
    let message: String?
}
