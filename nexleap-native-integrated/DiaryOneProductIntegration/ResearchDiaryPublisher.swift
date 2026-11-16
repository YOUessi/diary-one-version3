import Foundation

/// The only boundary from an admitted R2 research attempt into the consumer
/// Diary archive. It never reads Photos, opens media bytes, or performs I/O
/// outside the two local stores supplied at initialization.
actor ResearchDiaryPublisher {
    private let rawAssetStore: FileRawAssetStore
    private let diaryArchive: FileDiaryArchive
    private let now: @Sendable () -> Date

    init(
        rawAssetStore: FileRawAssetStore,
        diaryArchive: FileDiaryArchive,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.rawAssetStore = rawAssetStore
        self.diaryArchive = diaryArchive
        self.now = now
    }

    /// Revalidates current source identity/day before publishing. The attempt
    /// must already have passed JobRecoveryCoordinator.receivePersistedResult.
    func publish(
        _ attempt: X02ResearchAttempt,
        receipt: ResearchEvidenceReceipt,
        completing run: DiaryPipelineRun
    ) async throws -> DiaryDayResult {
        guard attempt.request.revision == .r2 else {
            throw ResearchAdmissionError.invalid("Diary publication requires R2")
        }
        try receipt.validate(manifestData: attempt.request.manifestData)
        guard receipt.revision == attempt.request.revision,
              receipt.sessionID == attempt.request.sessionID,
              receipt.manifestSHA256 == attempt.request.manifestSHA256,
              Set(receipt.selectedRawAssetIDs) == attempt.request.rawAssetIDs else {
            throw ResearchAdmissionError.invalid("Diary receipt/request binding")
        }
        let ledger = try await rawAssetStore.snapshot()
        for source in receipt.sourceSnapshots {
            guard ledger.assets.filter({ $0.id == source.id }) == [source] else {
                throw ResearchAdmissionError.invalid("imported source changed or was removed")
            }
        }
        let sources = receipt.sourceSnapshots
        guard sources.allSatisfy({ $0.source == .photoLibraryTest }),
              let day = sources.first?.localDay,
              sources.allSatisfy({ $0.localDay == day }),
              run.day == day,
              [.x02StagedPreview, .cloudJobR2].contains(run.mode) else {
            throw ResearchAdmissionError.invalid("current Diary source/day binding")
        }
        let rawByID = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0) })
        let visible = attempt.visibleItems
        let blocked = attempt.coverageState != "COMPLETE" || attempt.deliveryState == "PIPELINE_BLOCKED"
        let state = try publicationState(attempt: attempt, visible: visible, blocked: blocked)
        let visibleMomentIDs = Set(visible.flatMap(\.momentIDs))
        // A complete Empty Day still covered its submitted originals. Retaining
        // every admitted Moment prevents the consumer from misreporting those
        // already processed originals as new/unsynced recordings.
        let selectedMoments = blocked ? [] : attempt.moments
        guard blocked || visibleMomentIDs.isSubset(of: Set(selectedMoments.map(\.momentID))) else {
            throw ResearchAdmissionError.invalid("published moment coverage")
        }
        let moments = try selectedMoments.map { try makeMoment($0, rawByID: rawByID) }
        let momentByObservation = Dictionary(
            uniqueKeysWithValues: selectedMoments.flatMap { moment in
                moment.observationIDs.map { ($0, moment.momentID) }
            }
        )
        let chapters = blocked ? [] : try visible.filter { $0.kind == "CHAPTER" }.map {
            try makeChapter($0, momentByObservation: momentByObservation)
        }
        let ahas = blocked ? [] : try visible.filter { $0.kind == "AHA" }.map {
            try makeAha($0, momentByObservation: momentByObservation)
        }
        let resultDigest = PinnedResearchSchema.digest(attempt.resultData)
        let timestamp = now()
        let candidate = DiaryDayResult(
            id: "r2-\(attempt.id)",
            day: day,
            revisionID: resultDigest,
            pipelineVersion: attempt.pipelineVersion,
            state: state,
            moments: moments,
            chapters: chapters,
            ahas: ahas,
            acceptedAt: timestamp
        )
        var completed = run
        completed.updatedAt = timestamp
        completed.resultID = candidate.id
        if blocked {
            completed.phase = .failed
            completed.errorMessage = "R2 result was blocked and published no curated memory."
        } else {
            completed.phase = .ready
            completed.errorMessage = nil
        }
        return try await diaryArchive.publishResultIdempotently(candidate, completing: completed)
    }

    private func publicationState(
        attempt: X02ResearchAttempt,
        visible: [ResearchMemoryItem],
        blocked: Bool
    ) throws -> DiaryDayState {
        if blocked { return .pipelineBlocked }
        let chapters = visible.filter { $0.kind == "CHAPTER" }
        let ahas = visible.filter { $0.kind == "AHA" }
        switch attempt.semanticState {
        case "CHAPTER_DAY":
            guard !chapters.isEmpty else { break }
            return .chapterDay
        case "HIGHLIGHT_DAY":
            guard chapters.isEmpty, ahas.count == 1 else { break }
            return .highlightDay
        case "EMPTY_DAY":
            guard visible.isEmpty, attempt.deliveryState == "NO_GROUNDED_MEMORY" else { break }
            return .emptyDay
        default:
            break
        }
        throw ResearchAdmissionError.invalid("Diary semantic/publication state")
    }

    private func makeMoment(
        _ item: ResearchMomentItem,
        rawByID: [UUID: RawAsset]
    ) throws -> DiaryMoment {
        let sources = try item.rawAssetIDs.map { id -> RawAsset in
            guard let source = rawByID[id] else {
                throw ResearchAdmissionError.invalid("published moment source")
            }
            return source
        }
        guard let primary = sources.first else {
            throw ResearchAdmissionError.invalid("empty published moment")
        }
        return DiaryMoment(
            id: item.momentID,
            rawAssetID: primary.id,
            mediaKind: primary.kind == .video ? .video5s : .photo,
            mediaReference: primary.relativeMediaPath,
            capturedAt: sources.map(\.capturedAt).min() ?? primary.capturedAt,
            evidenceFrameIDs: item.evidenceFrameIDs,
            rawAssetIDs: item.rawAssetIDs,
            observationIDs: item.observationIDs,
            sequenceIndex: item.sequenceIndex,
            roles: item.roles,
            timeLabel: item.timeLabel
        )
    }

    private func makeChapter(
        _ item: ResearchMemoryItem,
        momentByObservation: [String: String]
    ) throws -> DiaryChapter {
        let heroMomentID = try resolvedHeroMoment(item, momentByObservation: momentByObservation)
        return DiaryChapter(
            id: item.memoryID,
            title: item.title,
            story: item.text,
            timeLabel: item.timeLabel,
            tagIDs: item.tagIDs,
            momentIDs: item.momentIDs,
            heroMomentID: heroMomentID,
            userNote: nil,
            evidenceFrameIDs: item.evidenceFrameIDs,
            candidateID: item.candidateID,
            heroAssetID: item.heroAssetID,
            selectedMedia: item.selectedMedia.map(makeSelectedMedia),
            evidenceSupport: try support(item.evidenceSupport),
            groundedClaims: try item.claims.map(makeClaim),
            publicationStatus: item.publicationStatus
        )
    }

    private func makeAha(
        _ item: ResearchMemoryItem,
        momentByObservation: [String: String]
    ) throws -> DiaryAha {
        let heroMomentID = try resolvedHeroMoment(item, momentByObservation: momentByObservation)
        return DiaryAha(
            id: item.memoryID,
            momentLine: item.text,
            timeLabel: item.timeLabel,
            tagIDs: item.tagIDs,
            heroMomentID: heroMomentID,
            title: item.title,
            momentIDs: item.momentIDs,
            evidenceFrameIDs: item.evidenceFrameIDs,
            candidateID: item.candidateID,
            heroAssetID: item.heroAssetID,
            selectedMedia: item.selectedMedia.map(makeSelectedMedia),
            evidenceSupport: try support(item.evidenceSupport),
            groundedClaims: try item.claims.map(makeClaim),
            publicationStatus: item.publicationStatus
        )
    }

    private func resolvedHeroMoment(
        _ item: ResearchMemoryItem,
        momentByObservation: [String: String]
    ) throws -> String {
        let hero = item.selectedMedia.filter { $0.rawAssetID == item.heroAssetID }
        guard hero.count == 1,
              let momentID = momentByObservation[hero[0].observationID],
              item.momentIDs.contains(momentID) else {
            throw ResearchAdmissionError.invalid("published hero moment")
        }
        return momentID
    }

    private func makeSelectedMedia(_ item: ResearchSelectedMediaItem) -> DiarySelectedMedia {
        DiarySelectedMedia(
            rawAssetID: item.rawAssetID,
            sourceAssetID: item.sourceAssetID,
            observationID: item.observationID,
            role: item.role,
            sourceMediaKind: item.mediaKind,
            previewFormat: item.previewFormat,
            evidenceFrameIDs: item.evidenceFrameIDs,
            qualityScore: item.qualityScore,
            motifs: item.motifs
        )
    }

    private func makeClaim(_ item: ResearchMemoryClaim) throws -> DiaryGroundedFact {
        guard let grade = DiaryEvidenceSupportGrade(rawValue: item.supportGrade) else {
            throw ResearchAdmissionError.invalid("published claim support")
        }
        return DiaryGroundedFact(
            id: item.factID,
            text: item.text,
            evidenceFrameIDs: item.evidenceFrameIDs,
            supportGrade: grade
        )
    }

    private func support(_ value: String) throws -> DiaryEvidenceSupportGrade {
        guard let result = DiaryEvidenceSupportGrade(rawValue: value) else {
            throw ResearchAdmissionError.invalid("published memory support")
        }
        return result
    }
}
