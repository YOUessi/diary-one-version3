import Foundation

struct ResearchRequestSnapshot: Sendable {
    let revision: ResearchAlgorithmRevision
    let manifestData: Data
    let manifestSHA256: String
    let sessionID: String
    let rawAssetIDs: Set<UUID>
    fileprivate let assets: [ResearchJSONValue]
    fileprivate init(revision: ResearchAlgorithmRevision, manifestData: Data, sessionID: String, rawAssetIDs: Set<UUID>, assets: [ResearchJSONValue]) {
        self.revision = revision
        self.manifestData = manifestData
        self.manifestSHA256 = PinnedResearchSchema.digest(manifestData)
        self.sessionID = sessionID
        self.rawAssetIDs = rawAssetIDs
        self.assets = assets
    }
}

struct ResearchMemoryItem: Equatable, Sendable {
    let memoryID: String
    let candidateID: String
    let kind: String
    let title: String
    let text: String
    let timeLabel: String
    let tagIDs: [String]
    let momentIDs: [String]
    let heroAssetID: UUID
    let groupedAssetIDs: [UUID]
    let selectedMedia: [ResearchSelectedMediaItem]
    let evidenceSupport: String
    let evidenceFrameIDs: [String]
    let claims: [ResearchMemoryClaim]
    let publicationStatus: String
    let visibility: String
    let surfaceState: String
    let isVisiblePreview: Bool

    var selectedAssetIDs: [UUID] { selectedMedia.map(\.rawAssetID) }
}

struct ResearchSelectedMediaItem: Equatable, Sendable {
    let rawAssetID: UUID
    let sourceAssetID: String
    let observationID: String
    let role: String
    let mediaKind: String
    let previewFormat: String
    let evidenceFrameIDs: [String]
    let qualityScore: Double
    let motifs: [String]
}

struct ResearchMemoryClaim: Equatable, Sendable {
    let factID: String
    let text: String
    let evidenceFrameIDs: [String]
    let supportGrade: String
}

struct ResearchMomentItem: Equatable, Sendable {
    let momentID: String
    let rawAssetIDs: [UUID]
    let observationIDs: [String]
    let sequenceIndex: Int
    let roles: [String]
    let timeLabel: String
    let evidenceFrameIDs: [String]
}

/// Deliberately not a DiaryDayResult. It has no real-day or automatic publishing API.
struct X02ResearchAttempt: Sendable {
    let request: ResearchRequestSnapshot
    let resultData: Data
    let runID: String
    let semanticState: String
    let deliveryState: String
    let coverageState: String
    let pipelineVersion: String
    let moments: [ResearchMomentItem]
    let items: [ResearchMemoryItem]
    var visibleItems: [ResearchMemoryItem] { items.filter(\.isVisiblePreview) }
    var id: String {
        PinnedResearchSchema.digest(Data((request.sessionID.lowercased() + ":" + runID.lowercased()).utf8))
    }
    fileprivate init(request: ResearchRequestSnapshot, resultData: Data, runID: String,
        semanticState: String, deliveryState: String, coverageState: String,
        pipelineVersion: String, moments: [ResearchMomentItem], items: [ResearchMemoryItem]) {
        self.request = request; self.resultData = resultData; self.runID = runID
        self.semanticState = semanticState; self.deliveryState = deliveryState
        self.coverageState = coverageState; self.pipelineVersion = pipelineVersion
        self.moments = moments; self.items = items
    }
}

/// APP079: isolated OFFLINE structure/reference admission. No URLSession, image
/// access, old-archive writes, UI wiring, or certification of model semantics.
struct X02V041ResearchAdapter: Sendable {
    // Compatibility constants describe R1 only. Instance admission always uses
    // its explicit revision and the matching schema bytes.
    static let candidate = "codex_app_20260904_r1"
    static let inputSHA256 = "b2b6772a617d21a1f570b7c875203e947e4b0c0720e04b2b9839f4ff9cc7340f"
    static let outputSHA256 = "8ac32d76ec0a62170407a377fc46532c0cfc584e747a79178109e0724996d2b8"
    let revision: ResearchAlgorithmRevision
    private let inputSchema: PinnedResearchSchema
    private let outputSchema: PinnedResearchSchema

    init(revision: ResearchAlgorithmRevision = .r1) throws {
        self.revision = revision
        inputSchema = try .bundled(revision.inputSchemaResourceName, sha256: revision.inputSHA256)
        outputSchema = try .bundled(revision.outputSchemaResourceName, sha256: revision.outputSHA256)
    }

    /// Validates manifest structure and exact caller-supplied local identities.
    /// It does not imply evidence files exist or bytes were verified/uploaded.
    func prepareRequest(manifestData: Data, expectedRawAssetIDs: Set<UUID>) throws -> ResearchRequestSnapshot {
        let manifest = try decode(manifestData, limit: 2 * 1_024 * 1_024)
        try inputSchema.validate(manifest)
        let assets = try manifest.list("assets")
        var rawIDs = Set<UUID>(), sourceIDs = Set<String>(), frameIDs = Set<String>(), paths = Set<String>()
        for (index, asset) in assets.enumerated() {
            let source = try asset.text("asset_id")
            let rawID = try Self.assetUUID(source)
            try require(rawIDs.insert(rawID).inserted && sourceIDs.insert(source).inserted, "duplicate asset")
            try require(asset.integer("sequence_index") == index, "sequence gap")
            let photo = try asset.text("media_kind") == "PHOTO"
            let windows = try asset.integer("evidence_window_count")
            let frames = try asset.list("frames")
            var lastTimestamp = -1
            for (frameIndex, frame) in frames.enumerated() {
                let frameID = try frame.text("frame_id")
                let path = try frame.text("relative_path")
                let parts = path.split(separator: "/", omittingEmptySubsequences: false)
                try require(!path.hasPrefix("/") && !path.contains("\\") && !path.contains(":")
                    && !path.contains("%") && parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }, "unsafe frame path")
                try require(frameIDs.insert(frameID).inserted && paths.insert(path).inserted, "duplicate frame/path")
                try require(frame.integer("window_count") == windows, "frame window count")
                let expectedWindow = photo || windows == 1 ? 0 : frameIndex / 2
                let expectedOffset = photo ? 4_500 : windows == 1 ? [1_500, 4_500, 7_500][frameIndex] : [1_500, 7_500][frameIndex % 2]
                let role = photo ? "PHOTO_REPRESENTATIVE" : expectedOffset == 1_500 ? "WINDOW_EARLY" : expectedOffset == 4_500 ? "WINDOW_MIDDLE" : "WINDOW_LATE"
                try require(frame.integer("window_index") == expectedWindow && frame.integer("canonical_offset_ms") == expectedOffset, "frame window/offset")
                try require(frame.text("sample_role") == role, "sample role")
                if !photo {
                    let timestamp = try frame.integer("source_timestamp_ms")
                    try require(timestamp > lastTimestamp && timestamp <= asset.integer("original_duration_ms"), "clip sampling chronology")
                    lastTimestamp = timestamp
                }
            }
        }
        try require(rawIDs == expectedRawAssetIDs, "local asset identity set")
        return try ResearchRequestSnapshot(revision: revision, manifestData: manifestData,
            sessionID: manifest.required("session").text("session_id"), rawAssetIDs: rawIDs, assets: assets)
    }

    /// Optional byte gate for the future uploader. Never reads a file itself.
    func verifyFrameBytes(_ data: Data, frameID: String, request: ResearchRequestSnapshot) throws {
        try require(request.revision == revision, "request revision mismatch")
        let frames = try request.assets.flatMap { try $0.list("frames") }
        guard let frame = frames.first(where: { $0["frame_id"] == .string(frameID) }) else {
            throw ResearchAdmissionError.invalid("unknown frame")
        }
        try require(!data.isEmpty && data.count <= 4 * 1_024 * 1_024, "frame byte budget")
        try require(PinnedResearchSchema.digest(data) == frame.text("sha256"), "frame bytes/hash")
    }

    func admit(resultData: Data, request: ResearchRequestSnapshot) throws -> X02ResearchAttempt {
        try require(request.revision == revision, "request revision mismatch")
        let result = try decode(resultData, limit: 16 * 1_024 * 1_024)
        try outputSchema.validate(result)
        try require(result.text("session_id") == request.sessionID, "session binding")
        try require(result.text("bundle_manifest_sha256") == request.manifestSHA256, "original manifest byte binding")
        let trace = try result.required("trace")
        try require(trace.text("input_bundle_version") == revision.bundleVersion, "input trace version")
        try require(trace.text("pipeline_version") == "X02_STAGED_REAL_MEDIA_PREVIEW_V04_1", "pipeline identity")
        try require(trace.integer("originals_uploaded") == 0, "originals must not be uploaded")
        try require(trace.text("s13_status") == "NOT_EXECUTED_IN_WEB_PREVIEW", "S13 is not a produced video")
        let assetMap = try keyed(request.assets, "asset_id")
        let sourceOrder = try request.assets.map { try $0.text("asset_id") }
        let observations = try result.list("observations")
        let observationMap = try keyed(observations, "id")
        try require(observations.map { $0["source_asset_id"] } == sourceOrder.map { .string($0) }, "observation coverage/order")
        try require(trace.integer("asset_count") == sourceOrder.count, "trace asset count")
        var facts: [String: ResearchJSONValue] = [:], factSources: [String: String] = [:]
        var unresolved = Set<String>()
        for observation in observations {
            let source = try observation.text("source_asset_id")
            let asset = try lookup(assetMap, source, "observation source")
            try require(Self.assetUUID(observation.text("asset_id")) == Self.assetUUID(source), "observation asset identity")
            try require(observation.text("media_kind") == asset.text("media_kind"), "observation media kind")
            let allowed = try strings(asset.list("frames").map { try $0.required("frame_id") })
            let evidence = try stringList(observation, "evidence_frame_ids")
            try require(Set(evidence).isSubset(of: Set(allowed)), "observation frame source")
            if try observation.text("status") == "FAILED" { unresolved.insert(source) }
            for fact in try observation.list("facts") {
                let id = try fact.text("fact_id")
                try require(facts.updateValue(fact, forKey: id) == nil, "duplicate fact")
                factSources[id] = source
                let references = try stringList(fact, "evidence_frame_ids")
                try require(!references.isEmpty && Set(references).isSubset(of: Set(evidence)), "fact frame source")
            }
        }
        try require(Set(stringList(result, "unresolved_asset_ids")) == unresolved, "unresolved coverage")
        let decision = try result.required("decision_trace")
        if let requiredPolicies = revision.requiredRuntimePolicies {
            let policies = try decision.required("runtime_policies")
            try require(policies.object == requiredPolicies.mapValues(ResearchJSONValue.string), "runtime policy identity")
        } else {
            // R2 can run old V03 inputs, so the legacy top-level schema and V03
            // trace alone must not let its receipt be archived under R1.
            try require(decision["runtime_policies"] == nil, "unexpected runtime policy revision")
        }
        let batching = try decision.required("perception_batching")
        try require(batching["coverage_status"] == result["coverage_status"]
            && batching["unresolved_asset_ids"] == result["unresolved_asset_ids"], "coverage ledger")
        try require((try result.text("coverage_status") == "COMPLETE") == unresolved.isEmpty, "coverage status truth")
        let selectedEvidence = try decision.required("evidence_selection").list("selected")
        let expectedFrames = try request.assets.flatMap { try $0.list("frames") }
        try require(selectedEvidence.map { $0["frame_id"] } == expectedFrames.map { $0["frame_id"] }, "evidence ledger/order")
        try require(trace.integer("evidence_frame_count") == expectedFrames.count, "frame count")
        for (index, selected) in selectedEvidence.enumerated() {
            let source = try selected.text("source_asset_id")
            let asset = try lookup(assetMap, source, "evidence source")
            try require(asset.list("frames").contains { $0["frame_id"] == selected["frame_id"] }, "evidence ledger frame owner")
            try require(selected.integer("selection_order") == index
                && Self.assetUUID(selected.text("asset_id")) == Self.assetUUID(source)
                && selected.text("media_kind") == asset.text("media_kind"), "evidence ledger identity")
            for field in ["canonical_offset_ms", "source_timestamp_ms", "sample_role", "window_count", "window_index"] {
                try require(selected[field] == expectedFrames[index][field], "evidence ledger " + field)
            }
        }
        let momentValues = try result.list("moments")
        let momentMap = try keyed(momentValues, "id")
        var moments: [ResearchMomentItem] = []
        var partitionedObservations = Set<String>()
        var momentIDByObservation: [String: String] = [:]
        for (index, moment) in momentValues.enumerated() {
            let momentID = try moment.text("id")
            let members = try stringList(moment, "observation_ids")
            try require(!members.isEmpty && Set(members).count == members.count, "moment observation references")
            let sources = try members.map { try lookup(observationMap, $0, "moment observation").text("source_asset_id") }
            try require(sources == stringList(moment, "source_asset_ids"), "moment source binding")
            let rawIDs = try stringList(moment, "asset_ids").map(Self.assetUUID)
            try require(rawIDs == sources.map(Self.assetUUID), "moment asset binding")
            let roles = try stringList(moment, "roles")
            try require(roles.count == members.count && roles.allSatisfy(nonEmpty), "moment role binding")
            try require(moment.integer("sequence_index") == index && nonEmpty(try moment.text("time_label")), "moment order/time")
            var evidence: [String] = []
            var seenEvidence = Set<String>()
            for member in members {
                try require(partitionedObservations.insert(member).inserted, "moment observation partition")
                try require(momentIDByObservation.updateValue(momentID, forKey: member) == nil, "moment observation owner")
                for frame in try stringList(lookup(observationMap, member, "moment observation"), "evidence_frame_ids")
                    where seenEvidence.insert(frame).inserted {
                    evidence.append(frame)
                }
            }
            moments.append(ResearchMomentItem(momentID: momentID, rawAssetIDs: rawIDs,
                observationIDs: members, sequenceIndex: index, roles: roles,
                timeLabel: try moment.text("time_label"), evidenceFrameIDs: evidence))
        }
        try require(partitionedObservations == Set(observationMap.keys), "moment observation coverage")
        let outcomes = try result.list("selected_memory_outcomes")
        try validateAxes(result, outcomes: outcomes, unresolved: unresolved)
        var outcomeMap: [String: ResearchJSONValue] = [:]
        for outcome in outcomes {
            let key = try outcome.text("memory_type") + ":" + outcome.text("memory_id")
            try require(outcomeMap.updateValue(outcome, forKey: key) == nil, "duplicate outcome")
        }
        let chapters = try result.list("chapters"), ahas = try result.list("ahas")
        let chapterCandidates = try keyed(decision.list("chapter_candidates"), "candidate_id")
        let ahaCandidates = try keyed(decision.list("aha_candidates"), "candidate_id")
        var items: [ResearchMemoryItem] = [], usedOutcomes = Set<String>(), usedCandidates = Set<String>()
        for (kind, memories) in [("CHAPTER", chapters), ("AHA", ahas)] {
            for memory in memories {
                let id = try memory.text("id"), candidateID = try memory.text("candidate_id")
                let key = kind + ":" + id
                try require(usedOutcomes.insert(key).inserted && usedCandidates.insert(candidateID).inserted, "duplicate memory")
                let title = try memory.text("title"), story = try memory.text("story"), timeLabel = try memory.text("time_label")
                let tags = try stringList(memory, "tags")
                let memoryMomentIDs = try stringList(memory, "moment_ids")
                try require(nonEmpty(title) && nonEmpty(story) && nonEmpty(timeLabel), "memory copy")
                try require(tags.count <= 4 && Set(tags).count == tags.count && tags.allSatisfy(nonEmpty), "memory tags")
                try require(!memoryMomentIDs.isEmpty && Set(memoryMomentIDs).count == memoryMomentIDs.count
                    && Set(memoryMomentIDs).isSubset(of: Set(momentMap.keys)), "memory moments")
                let outcome = try lookup(outcomeMap, key, "missing outcome")
                let candidate = try lookup(kind == "CHAPTER" ? chapterCandidates : ahaCandidates, candidateID, "selected candidate")
                try require(candidate.text("selection_status") == "SELECTED", "unselected candidate")
                let grouped: [String]
                if kind == "CHAPTER" {
                    let memberIDs = try stringList(candidate, "observation_ids")
                    let identity = try memory.required("storyline_identity")
                    try require(identity == candidate.required("storyline_identity"), "storyline identity mismatch")
                    let beatIDs = try identity.list("beat_map").map { try $0.text("observation_id") }
                    try require(beatIDs == memberIDs && Set(memberIDs).count == memberIDs.count, "full group/beat map")
                    for beat in try identity.list("beat_map") {
                        let observation = try lookup(observationMap, beat.text("observation_id"), "beat observation")
                        let allowedFacts = try observation.list("facts").map { try $0.text("fact_id") }
                        try require(Set(stringList(beat, "fact_ids")).isSubset(of: Set(allowedFacts)), "beat fact ownership")
                    }
                    grouped = try memberIDs.map { try lookup(observationMap, $0, "group observation").text("source_asset_id") }
                    try require(grouped == stringList(candidate, "source_asset_ids"), "group source assets")
                } else { grouped = [try candidate.text("source_asset_id")] }
                let momentSources = try memoryMomentIDs.flatMap { try stringList(lookup(momentMap, $0, "memory moment"), "source_asset_ids") }
                try require(Set(grouped).isSubset(of: Set(momentSources)), "memory group/moment references")
                let selected = try memory.list("selected_media")
                let selectedIDs = try selected.map { try Self.assetUUID($0.text("asset_id")) }
                let hero = try Self.assetUUID(memory.text("hero_asset_id"))
                let requiredMediaCount: ClosedRange<Int> = kind == "CHAPTER" ? 3...5 : 1...1
                try require(requiredMediaCount.contains(selected.count)
                    && Set(selectedIDs).count == selectedIDs.count && selectedIDs.contains(hero), "hero/selected membership")
                var selectedMedia: [ResearchSelectedMediaItem] = []
                var heroMomentID: String?
                for media in selected {
                    let source = try media.text("source_asset_id")
                    let asset = try lookup(assetMap, source, "selected source")
                    let observation = try lookup(observationMap, media.text("observation_id"), "selected observation")
                    try require(grouped.contains(source), "selected outside full group")
                    try require(Self.assetUUID(media.text("asset_id")) == Self.assetUUID(source), "selected asset ID")
                    try require(media.text("media_kind") == asset.text("media_kind"), "selected media kind")
                    try require(observation.text("source_asset_id") == source && observation.text("status") == "OBSERVED", "selected observation source/status")
                    let previewFormat = try media.text("preview_format")
                    guard let quality = media["quality_score"]?.number,
                          let observationQuality = observation["quality_score"]?.number else {
                        throw ResearchAdmissionError.invalid("selected quality")
                    }
                    let motifs = try stringList(media, "motifs")
                    try require(previewFormat == "PHOTO_EVIDENCE" && unitInterval(quality)
                        && abs(quality - observationQuality) < 0.000_001
                        && Set(motifs) == Set(try stringList(observation, "motifs")), "selected presentation binding")
                    let frames = try stringList(media, "evidence_frame_ids")
                    let allowed = try asset.list("frames").map { try $0.text("frame_id") }
                    try require(!frames.isEmpty && Set(frames).count == frames.count
                        && Set(frames).isSubset(of: Set(allowed)), "selected frame binding")
                    guard let memberMomentID = momentIDByObservation[try media.text("observation_id")],
                          memoryMomentIDs.contains(memberMomentID) else {
                        throw ResearchAdmissionError.invalid("selected moment binding")
                    }
                    if kind == "CHAPTER" {
                        let role = try Self.assetUUID(media.text("asset_id")) == hero ? "HERO" : "SUPPORT"
                        try require(media.text("role") == role, "hero role")
                    } else { try require(media.text("role") == "CORE", "Aha core role") }
                    if try Self.assetUUID(media.text("asset_id")) == hero { heroMomentID = memberMomentID }
                    selectedMedia.append(try ResearchSelectedMediaItem(rawAssetID: Self.assetUUID(media.text("asset_id")),
                        sourceAssetID: source, observationID: media.text("observation_id"), role: media.text("role"),
                        mediaKind: media.text("media_kind"), previewFormat: previewFormat,
                        evidenceFrameIDs: frames, qualityScore: quality, motifs: motifs))
                }
                try require(heroMomentID != nil, "hero moment binding")
                let groupFrames = try grouped.flatMap { try lookup(assetMap, $0, "group asset").list("frames").map { try $0.text("frame_id") } }
                let memoryFrames = try stringList(memory, "evidence_frame_ids")
                try require(!memoryFrames.isEmpty && Set(memoryFrames).count == memoryFrames.count
                    && Set(memoryFrames).isSubset(of: Set(groupFrames)), "memory frames")
                var claimFrames = Set<String>()
                var claims: [ResearchMemoryClaim] = []
                for claim in try memory.list("claims") {
                    let claimID = try claim.text("fact_id")
                    try require(claim == lookup(facts, claimID, "claim fact") && grouped.contains(factSources[claimID] ?? ""), "claim fact/source")
                    let frames = try stringList(claim, "evidence_frame_ids")
                    claimFrames.formUnion(frames)
                    claims.append(try ResearchMemoryClaim(factID: claimID, text: claim.text("text"),
                        evidenceFrameIDs: frames, supportGrade: claim.text("support_grade")))
                }
                try require(!claims.isEmpty && Set(memoryFrames) == claimFrames, "claim evidence union")
                let expectedSupport = claims.allSatisfy { $0.supportGrade == "STRONG" } ? "STRONG"
                    : claims.contains { $0.supportGrade == "WEAK" } ? "LIMITED" : "MODERATE"
                let evidenceSupport = try memory.text("evidence_support")
                try require(evidenceSupport == expectedSupport, "memory evidence support")
                let visible = try outcome.text("visibility_state") == "VISIBLE_PREVIEW"
                try require(visible == (try result.text("coverage_status") == "COMPLETE"), "memory visibility/coverage")
                if visible {
                    try require(memory.text("publication_status") == "STAGED_PREVIEW_VALIDATED"
                        && outcome.text("media_state") == "S10_MEDIA_READY"
                        && result.text("coverage_status") == "COMPLETE"
                        && result.text("delivery_state") != "PIPELINE_BLOCKED", "visible qualification")
                } else { try require(memory.text("publication_status") == "STAGED_PREVIEW_DIAGNOSTIC_ONLY", "diagnostic publication") }
                items.append(try ResearchMemoryItem(memoryID: id, candidateID: candidateID, kind: kind,
                    title: title, text: story, timeLabel: timeLabel, tagIDs: tags, momentIDs: memoryMomentIDs,
                    heroAssetID: hero, groupedAssetIDs: grouped.map(Self.assetUUID), selectedMedia: selectedMedia,
                    evidenceSupport: evidenceSupport, evidenceFrameIDs: memoryFrames, claims: claims,
                    publicationStatus: memory.text("publication_status"), visibility: outcome.text("visibility_state"),
                    surfaceState: outcome.text("surface_state"), isVisiblePreview: visible))
            }
        }
        // Copy/media-blocked selections may have no deliverable memory object.
        for (key, outcome) in outcomeMap where !usedOutcomes.contains(key) {
            try require(outcome.text("visibility_state") == "DIAGNOSTIC_ONLY"
                && (outcome.text("surface_state") == "COPY_BLOCKED" || outcome.text("media_state") == "S10_MEDIA_BLOCKED"), "orphan visible/diagnostic outcome")
        }
        return try X02ResearchAttempt(request: request, resultData: resultData, runID: trace.text("run_id"),
            semanticState: result.text("semantic_day_state"), deliveryState: result.text("delivery_state"),
            coverageState: result.text("coverage_status"), pipelineVersion: trace.text("pipeline_version"),
            moments: moments, items: items)
    }

    static func assetUUID(_ source: String) throws -> UUID {
        let value = source.hasPrefix("asset_") ? String(source.dropFirst(6)) : source
        guard value.count == 36, let uuid = UUID(uuidString: value) else { throw ResearchAdmissionError.invalid("asset UUID") }
        return uuid
    }

    /// Derived from the pinned runtime's independent state axes, not from array emptiness.
    private func validateAxes(_ result: ResearchJSONValue, outcomes: [ResearchJSONValue], unresolved: Set<String>) throws {
        let partial = try result.text("coverage_status") == "PARTIAL_UNRESOLVED"
        let chapterCount = outcomes.filter { $0["memory_type"] == .string("CHAPTER") }.count
        let ahaCount = outcomes.filter { $0["memory_type"] == .string("AHA") }.count
        try require(chapterCount <= 4 && ahaCount <= 3, "selection limits")
        try require(Set(stringList(result, "unresolved_asset_ids")).count == result.list("unresolved_asset_ids").count, "duplicate unresolved asset")
        let semantic = partial ? "UNRESOLVED_DAY" : chapterCount > 0 ? "CHAPTER_DAY" : ahaCount > 0 ? "HIGHLIGHT_DAY" : "EMPTY_DAY"
        if !partial && chapterCount == 0 && ahaCount > 0 { try require(ahaCount == 1, "highlight selection count") }
        try require(result.text("semantic_day_state") == semantic, "semantic state derivation")
        let visible = outcomes.filter { $0["visibility_state"] == .string("VISIBLE_PREVIEW") }.count
        let fallback = outcomes.contains { $0["surface_state"] == .string("DETERMINISTIC_FALLBACK_VERIFIED") }
        let delivery = partial ? "PIPELINE_BLOCKED" : outcomes.isEmpty ? "NO_GROUNDED_MEMORY" : visible < outcomes.count
            ? (visible == 0 ? "PIPELINE_BLOCKED" : "READY_WITH_ITEM_BLOCKS")
            : fallback ? "READY_WITH_GROUNDED_COPY_FALLBACK" : "READY_PRIMARY_COPY"
        try require(result.text("delivery_state") == delivery, "delivery state derivation")
        try require(result.text("output_mode") == (delivery == "PIPELINE_BLOCKED" ? delivery : semantic), "output projection")
        let trace = try result.required("trace"), batching = try result.required("decision_trace").required("perception_batching")
        try require(batching.integer("max_assets") == 3 && batching.integer("max_frames") == 18
            && batching.integer("max_evidence_bytes") == 4 * 1_024 * 1_024, "batch contract")
        try require(batching.integer("run_max_model_call_attempts") == 96 && trace.integer("run_max_model_call_attempts") == 96
            && batching.integer("model_call_attempt_count") == trace.integer("model_call_attempted_count"), "call ledger")
        let attempts = try batching.list("attempts")
        _ = try keyed(attempts, "attempt_id")
        let terminal = try attempts.flatMap { try stringList($0, "terminal_unresolved_asset_ids") }
        try require(terminal.count == Set(terminal).count && Set(terminal) == unresolved, "terminal coverage ledger")
    }
    private func decode(_ data: Data, limit: Int) throws -> ResearchJSONValue {
        try require(!data.isEmpty && data.count <= limit, "JSON byte budget")
        return try JSONDecoder().decode(ResearchJSONValue.self, from: data)
    }
    private func require(_ condition: @autoclosure () throws -> Bool, _ reason: String) throws {
        guard try condition() else { throw ResearchAdmissionError.invalid(reason) }
    }
    private func nonEmpty(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    private func unitInterval(_ value: Double) -> Bool { value.isFinite && (0...1).contains(value) }
    private func strings(_ values: [ResearchJSONValue]) throws -> [String] {
        try values.map { guard let text = $0.string else { throw ResearchAdmissionError.invalid("string list") }; return text }
    }
    private func stringList(_ value: ResearchJSONValue, _ key: String) throws -> [String] { try strings(value.list(key)) }
    private func keyed(_ values: [ResearchJSONValue], _ key: String) throws -> [String: ResearchJSONValue] {
        var result: [String: ResearchJSONValue] = [:]
        for value in values { try require(result.updateValue(value, forKey: value.text(key)) == nil, "duplicate " + key) }
        return result
    }
    private func lookup(_ values: [String: ResearchJSONValue], _ key: String, _ reason: String) throws -> ResearchJSONValue {
        guard let value = values[key] else { throw ResearchAdmissionError.invalid(reason) }; return value
    }
}
