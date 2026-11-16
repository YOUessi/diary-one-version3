import AVFoundation
import Foundation

struct V4RecapPlan: Sendable {
    struct Slide: Sendable { let assetID: String; let frameID: String }
    let slides: [Slide]
    var slideDuration: Double { 30.0 / Double(slides.count) }

    static func make(_ result: V4ChapterResult) -> Self? {
        // One hero per chapter fits the unchanged 30-second card down to 1s.
        // Never silently truncate chapters beyond that timeline budget.
        guard (1...30).contains(result.chapters.count) else { return nil }
        var candidates: [Slide] = []
        var seen = Set<String>()
        for chapter in result.chapters {
            // Two chapters may select different frames of the same video.
            // Keep each chapter's hero, even when its source asset repeats.
            seen.insert(result.editor == .direct ? chapter.hero_frame_id : chapter.hero_asset_id.lowercased())
            candidates.append(.init(assetID: chapter.hero_asset_id.lowercased(), frameID: chapter.hero_frame_id))
        }
        for chapter in result.chapters {
            for media in chapter.selected_media {
                let identity = result.editor == .direct ? media.representative_frame_id : media.asset_id.lowercased()
                guard seen.insert(identity).inserted else { continue }
                candidates.append(.init(assetID: media.asset_id.lowercased(), frameID: media.representative_frame_id))
            }
        }
        // The existing card says 30 seconds. BFF supports at most 10s/slide.
        // Repeated holds reuse real source images; no invented media is added.
        var slides = Array(candidates.prefix(max(8, result.chapters.count)))
        guard !slides.isEmpty else { return nil }
        let original = slides
        while slides.count < 3 { slides.append(original[slides.count % original.count]) }
        return .init(slides: slides)
    }
}

/// Recaps are derived, account-local artifacts. Chapter publication never waits
/// for rendering and is not rolled back when the rendering service is offline.
actor V4DailyRecapService {
    typealias Renderer = @Sendable (V4SavedRevision, V4ChapterResult, V4RecapPlan) async throws -> Void
    private struct Receipt: Codable {
        let jobID: String
        let revisionID: String
        let manifestHash: String
        let mediaHash: String
        let hasAudio: Bool
        let duration: Double
        let chapterCount: Int
    }
    private let root: URL
    private let client: V4BFFClient
    private let derivatives: V4DerivedMediaCache
    private let renderer: Renderer?
    private var retryAfter: [String: Date] = [:]
    private var serviceResumeAt = Date.distantPast
    private var backoffLoaded = false
    private struct Backoff: Codable {
        let version: Int
        let scope: String?
        let serviceResumeAt: Date
        let retries: [String: Date]
    }
    init(root: URL, client: V4BFFClient, renderer: Renderer? = nil) {
        self.root = root; self.client = client; self.renderer = renderer
        derivatives = V4DerivedMediaCache(root: root.appendingPathComponent("SourceClips"))
    }
    func allowRetry() throws {
        try restoreBackoff()
        retryAfter.removeAll()
        // User retry clears local-day failures, not server Retry-After.
        try persistBackoff()
    }
    private var backoffFile: URL { root.appendingPathComponent("RenderBackoff.json") }
    private func restoreBackoff() throws {
        guard !backoffLoaded else { return }
        if FileManager.default.fileExists(atPath: backoffFile.path) {
            let info = try backoffFile.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
            guard info.isSymbolicLink != true, info.isRegularFile == true,
                  (info.fileSize ?? Int.max) <= 1_024 * 1_024 else { throw V4IntegrationError.invalidResponse }
            let saved = try JSONDecoder().decode(Backoff.self, from: Data(contentsOf: backoffFile))
            guard saved.scope == client.expectedScope else { throw V4IntegrationError.unauthorized }
            guard saved.version == 1, saved.retries.count <= 256,
                  saved.serviceResumeAt.timeIntervalSince1970.isFinite,
                  saved.retries.allSatisfy({ UUID(uuidString: $0.key) != nil && $0.value.timeIntervalSince1970.isFinite }) else {
                throw V4IntegrationError.invalidResponse
            }
            serviceResumeAt = min(saved.serviceResumeAt, Date().addingTimeInterval(86400))
            retryAfter = saved.retries.mapValues { min($0, Date().addingTimeInterval(86400)) }
        }
        backoffLoaded = true
    }
    private func persistBackoff() throws {
        retryAfter = retryAfter.filter { $0.value > Date() }
        if retryAfter.count > 256 {
            let keep = retryAfter.sorted { $0.value > $1.value }.prefix(256)
            retryAfter = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var folder = root, flags = URLResourceValues(); flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        let saved = Backoff(version: 1, scope: client.expectedScope, serviceResumeAt: serviceResumeAt, retries: retryAfter)
        try JSONEncoder().encode(saved).write(to: backoffFile,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    private func key(_ saved: V4SavedRevision) -> String {
        PinnedResearchSchema.digest(Data("recap-v1:\(saved.jobID):\(saved.manifestSHA256):30".utf8))
    }
    func published(_ saved: V4SavedRevision) throws -> DailyRecapVM? {
        let key = key(saved), receiptURL = root.appendingPathComponent(key + ".json")
        guard FileManager.default.fileExists(atPath: receiptURL.path) else { return nil }
        let receipt = try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: receiptURL))
        let video = root.appendingPathComponent(key + ".mp4")
        guard receipt.jobID == saved.jobID, receipt.revisionID == saved.revisionID,
              receipt.manifestHash == saved.manifestSHA256,
              let bytes = try? Data(contentsOf: video, options: .mappedIfSafe),
              PinnedResearchSchema.digest(bytes) == receipt.mediaHash else { return nil }
        let chapter = saved.result?.chapters.first
        let poster: DiaryMediaVM? = chapter.flatMap { chapter in
            guard let asset = saved.assets.first(where: { $0.id.uuidString.lowercased() == chapter.hero_asset_id.lowercased() }),
                  let url = saved.mediaURLs[asset.id.uuidString.lowercased()] else { return nil }
            return .init(url: url, kind: asset.kind == .photo ? .photo : .video)
        }
        return .init(id: "v4-recap-" + saved.revisionID, media: .init(url: video, kind: .video), poster: poster,
            durationSeconds: receipt.duration, chapterCount: receipt.chapterCount, hasAudio: receipt.hasAudio)
    }
    func renderMissing(_ revisions: [V4SavedRevision]) async throws -> Bool {
        try restoreBackoff()
        guard Date() >= serviceResumeAt else { return false }
        var changed = false
        var attempted = 0
        var firstFailure: Error?
        // Bound actual render attempts, not the first three dates. Already
        // published recent days must not permanently starve older missing days.
        for saved in revisions where saved.status == "succeeded" {
            try Task.checkCancellation()
            guard attempted < 3 else { break }
            guard let result = saved.result, let plan = V4RecapPlan.make(result),
                  (try? published(saved)) == nil,
                  retryAfter[saved.revisionID, default: .distantPast] <= Date() else { continue }
            attempted += 1
            guard UUID(uuidString: saved.revisionID) != nil else { throw V4IntegrationError.invalidResponse }
            retryAfter[saved.revisionID] = Date().addingTimeInterval(300)
            // Persist before rendering. Restarting the app must not immediately
            // repeat a potentially expensive request with a lost response.
            try persistBackoff()
            do {
                if let renderer { try await renderer(saved, result, plan) }
                else { try await render(saved, result: result, plan: plan) }
                try Task.checkCancellation()
                retryAfter.removeValue(forKey: saved.revisionID)
                try persistBackoff()
                changed = true
            } catch is CancellationError { throw CancellationError() }
            catch V4IntegrationError.unauthorized { throw V4IntegrationError.unauthorized }
            catch let error as V4IntegrationError {
                if case let .rateLimited(seconds) = error {
                    let wait = seconds.isFinite ? min(86400, max(1, seconds)) : 60
                    serviceResumeAt = Date().addingTimeInterval(wait)
                    retryAfter[saved.revisionID] = serviceResumeAt
                    try persistBackoff()
                    // Rate limits and service-wide failures must not fan out
                    // into additional expensive render requests this pass.
                    throw error
                }
                if case .server = error {
                    serviceResumeAt = Date().addingTimeInterval(30)
                    try persistBackoff()
                    throw error
                }
                if firstFailure == nil { firstFailure = error }
            } catch let error as URLError {
                serviceResumeAt = Date().addingTimeInterval(30)
                try persistBackoff()
                throw error
            }
            catch { if firstFailure == nil { firstFailure = error } }
        }
        // The runtime refreshes completed recaps on both success and failure.
        // A bad local day therefore does not conceal successful later renders.
        if let firstFailure { throw firstFailure }
        return changed
    }
    private func render(_ saved: V4SavedRevision, result: V4ChapterResult, plan: V4RecapPlan) async throws {
        if plan.slides.count > 8 {
            // Old deployments accept only eight slides. Do not send a larger
            // paid render request until the server advertises its capacity.
            let health = try await V4BackendServices(client: client).health()
            guard health.ffmpeg_available == true,
                  let capacity = health.recap_capacity,
                  capacity.version == "NATIVE_RECAP_V2",
                  capacity.max_slides >= plan.slides.count else {
                throw V4IntegrationError.incompatibleBackend
            }
        }
        func field(_ name: String, _ text: String) -> V4MultipartPart {
            .init(name: name, filename: nil, mime: "text/plain", data: Data(text.utf8))
        }
        var parts = [field("slide_count", String(plan.slides.count)), field("fps", "24"),
            field("slide_duration_sec", String(plan.slideDuration))]
        var rendered: [String: ResearchRenderedAsset] = [:]
        var imageBytes = 0, audioBytes = 0
        for (index, slide) in plan.slides.enumerated() {
            try Task.checkCancellation()
            guard let asset = saved.assets.first(where: { $0.id.uuidString.lowercased() == slide.assetID }),
                  let source = saved.mediaURLs[slide.assetID], source.isFileURL else { throw V4IntegrationError.invalidResponse }
            if rendered[slide.assetID] == nil {
                let original = try Data(contentsOf: source, options: .mappedIfSafe)
                guard PinnedResearchSchema.digest(original) == asset.contentSHA256 else { throw V4IntegrationError.invalidResponse }
                rendered[slide.assetID] = try await ResearchEvidenceRenderer.render(source, kind: asset.kind, revision: .r2)
            }
            let submitted = saved.directFrames?[slide.frameID]
            guard let frameIndex = submitted?.index ?? Int(slide.frameID.split(separator: "_").last ?? ""),
                  let frames = rendered[slide.assetID]?.frames, frames.indices.contains(frameIndex) else { throw V4IntegrationError.invalidResponse }
            let jpeg = frames[frameIndex].jpeg
            if let submitted, PinnedResearchSchema.digest(jpeg) != submitted.sha256 {
                throw V4IntegrationError.invalidResponse
            }
            imageBytes += jpeg.count
            guard jpeg.count <= 12 * 1_024 * 1_024, imageBytes <= 32 * 1_024 * 1_024 else {
                throw V4IntegrationError.resourceLimit
            }
            parts.append(.init(name: "slide_\(index)", filename: "slide_\(index).jpg", mime: "image/jpeg", data: jpeg))
            if asset.kind == .video, let focus = saved.frameTimesMS[slide.frameID] {
                let clip = try await derivatives.hero(source: source, sourceHash: asset.contentSHA256, focusMS: focus)
                let tracks = try await AVURLAsset(url: clip).loadTracks(withMediaType: .audio)
                if !tracks.isEmpty {
                    let audio = try Data(contentsOf: clip, options: .mappedIfSafe)
                    audioBytes += audio.count
                    guard audio.count <= 8 * 1_024 * 1_024, audioBytes <= 64 * 1_024 * 1_024 else {
                        throw V4IntegrationError.resourceLimit
                    }
                    parts.append(.init(name: "audio_\(index)", filename: "audio_\(index).mp4", mime: "video/mp4", data: audio))
                    parts.append(field("audio_start_\(index)", "0"))
                }
            }
        }
        let (bytes, reportedAudio) = try await client.render(parts, path: "v1/share/daily-recap/render", mime: "video/mp4")
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let video = root.appendingPathComponent(key(saved) + ".mp4")
        let draft = root.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: draft) }
        try bytes.write(to: draft, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        let asset = AVURLAsset(url: draft)
        let duration = try await asset.load(.duration).seconds
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let hasAudio = !audioTracks.isEmpty
        guard duration.isFinite, abs(duration - 30) < 0.5, reportedAudio == hasAudio,
              !videoTracks.isEmpty else { throw V4IntegrationError.invalidResponse }
        try Task.checkCancellation()
        // Video then receipt: a crash between writes leaves no published resource.
        try bytes.write(to: video, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        let receipt = Receipt(jobID: saved.jobID, revisionID: saved.revisionID, manifestHash: saved.manifestSHA256,
            mediaHash: PinnedResearchSchema.digest(bytes), hasAudio: hasAudio, duration: duration, chapterCount: result.chapters.count)
        try JSONEncoder().encode(receipt).write(to: root.appendingPathComponent(key(saved) + ".json"),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
