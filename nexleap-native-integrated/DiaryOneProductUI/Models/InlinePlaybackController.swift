import AVFoundation
import Foundation
import Observation

enum InlinePlaybackPhase: String, Equatable {
    case poster, preparing, playing, paused, seeking, ended, failed, unavailable
}
struct InlinePlaybackState: Equatable {
    var phase: InlinePlaybackPhase = .poster
    var position: Double = 0
    var duration: Double?
    var muted = false
    var fraction: Double { guard let duration, duration > 0 else { return 0 }; return min(1, max(0, position / duration)) }
}
enum LocalVideoError: Error { case unavailable, unsupported, cancelled }
enum InlinePlaybackEvent {
    case position(Double), ended, failed, interrupted
}

@MainActor
protocol InlineVideoDriver: AnyObject {
    var player: AVPlayer? { get }
    var onEvent: ((InlinePlaybackEvent) -> Void)? { get set }
    func prepare(_ url: URL) async throws -> Double
    func play() throws
    func pause()
    func seek(to seconds: Double) async -> Bool
    func setMuted(_ muted: Bool)
    func release()
}

/// One driver per detail page. Async completions need both the same intent token and visible page.
@MainActor @Observable
final class InlinePlaybackController {
    private(set) var states: [String: InlinePlaybackState] = [:]
    private(set) var activeMediaID: String?
    @ObservationIgnored let driver: any InlineVideoDriver
    @ObservationIgnored private var visibleFractions: [String: Double] = [:]
    @ObservationIgnored private var isPageActive = true
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var resumeAfterSeek = false

    init(driver: any InlineVideoDriver) {
        self.driver = driver
        driver.onEvent = { [weak self] event in self?.receive(event) }
    }
    convenience init() { self.init(driver: LocalAVVideoDriver()) }

    func state(for id: String) -> InlinePlaybackState { states[id] ?? InlinePlaybackState() }

    func recordMeasuredDuration(_ duration: Double, for id: String) {
        guard duration.isFinite, duration > 0 else { markUnavailable(id); return }
        if state(for: id).duration == nil { states[id, default: .init()].duration = duration }
    }

    func setPageActive(_ active: Bool) {
        isPageActive = active
        if !active { pause() }
    }
    func setVisibility(_ fraction: Double, for id: String) {
        let value = fraction.isFinite ? min(1, max(0, fraction)) : 0
        visibleFractions[id] = value
        if activeMediaID == id, value < 0.5 {
            pause()
            if value == 0 { driver.release(); activeMediaID = nil }
        }
    }
    func markUnavailable(_ id: String) {
        if activeMediaID == id { pause(); driver.release(); activeMediaID = nil }
        states[id, default: .init()].phase = .unavailable
        states[id, default: .init()].duration = nil
    }

    func toggleMute(_ id: String) {
        states[id, default: .init()].muted.toggle()
        if activeMediaID == id { driver.setMuted(state(for: id).muted) }
    }

    func play(_ media: MemoryMediaVM) async {
        let id = media.id
        guard canOperate(id), media.kind == .originalVideo else { return }
        let prior = state(for: id)
        guard ![.preparing, .seeking, .playing].contains(prior.phase) else { return }
        guard let url = media.url, url.isFileURL else { markUnavailable(id); return }

        // Pause old playback before any new async preparation.
        pause()
        generation += 1
        let token = generation
        let reuse = activeMediaID == id && prior.duration != nil && prior.phase != .failed && prior.phase != .unavailable
        activeMediaID = id
        states[id, default: .init()].phase = .preparing
        do {
            if !reuse {
                driver.release()
                let duration = try await driver.prepare(url)
                guard valid(token, id) else { return }
                guard duration.isFinite, duration > 0 else { throw LocalVideoError.unavailable }
                states[id, default: .init()].duration = duration
            }
            guard valid(token, id) else { return }
            let position = prior.phase == .ended ? 0 : prior.position
            let finished = await driver.seek(to: position)
            guard valid(token, id) else { return }
            guard finished else { throw LocalVideoError.unsupported }
            states[id, default: .init()].position = position
            driver.setMuted(state(for: id).muted)
            try driver.play()
            states[id, default: .init()].phase = .playing
        } catch {
            guard valid(token, id) else { return }
            driver.release()
            activeMediaID = nil
            states[id, default: .init()].phase = (error as? LocalVideoError) == .unavailable ? .unavailable : .failed
            if state(for: id).phase == .unavailable { states[id, default: .init()].duration = nil }
        }
    }

    func pause() {
        generation += 1
        resumeAfterSeek = false
        driver.pause()
        for (id, value) in states where value.phase == .seeking {
            states[id, default: .init()].phase = .paused
        }
        guard let id = activeMediaID else { return }
        let phase = state(for: id).phase
        if [.playing, .preparing, .seeking].contains(phase) {
            states[id, default: .init()].phase = .paused
        }
        if phase == .preparing {
            driver.release()
            activeMediaID = nil
        }
    }
    func leavePage() {
        isPageActive = false
        pause()
        driver.release()
        activeMediaID = nil
    }

    func beginSeek(_ id: String) {
        guard canOperate(id), state(for: id).duration != nil,
              [.poster, .playing, .paused, .ended].contains(state(for: id).phase) else { return }
        let wasPlaying = activeMediaID == id && state(for: id).phase == .playing
        if activeMediaID != id {
            pause()
            driver.release()
            activeMediaID = nil
        }
        generation += 1
        resumeAfterSeek = wasPlaying
        driver.pause()
        states[id, default: .init()].phase = .seeking
    }
    func updateSeek(_ fraction: Double, for id: String) {
        guard state(for: id).phase == .seeking, fraction.isFinite,
              let duration = state(for: id).duration else { return }
        states[id, default: .init()].position = min(1, max(0, fraction)) * duration
    }
    func finishSeek(_ id: String) async {
        guard canOperate(id), state(for: id).phase == .seeking else { return }
        if activeMediaID != id {
            // Poster scrubbing records an in-session position without preparing/playing audio.
            // Explicit Play later seeks to this position before starting.
            states[id, default: .init()].phase = state(for: id).fraction >= 1 ? .ended : .paused
            return
        }
        let token = generation
        let resume = resumeAfterSeek
        let finished = await driver.seek(to: state(for: id).position)
        guard valid(token, id) else { return }
        resumeAfterSeek = false
        guard finished else { fail(id); return }
        if let duration = state(for: id).duration, state(for: id).position >= duration {
            states[id, default: .init()].phase = .ended
        } else if resume {
            do { try driver.play(); states[id, default: .init()].phase = .playing }
            catch { fail(id) }
        } else {
            states[id, default: .init()].phase = .paused
        }
    }
    func adjustSeek(_ seconds: Double, for id: String) async {
        guard let duration = state(for: id).duration, duration > 0 else { return }
        beginSeek(id)
        updateSeek((state(for: id).position + seconds) / duration, for: id)
        await finishSeek(id)
    }

    private func canOperate(_ id: String) -> Bool { isPageActive && (visibleFractions[id] ?? 0) >= 0.5 }
    private func valid(_ token: Int, _ id: String) -> Bool {
        token == generation && activeMediaID == id && canOperate(id)
    }
    private func fail(_ id: String) {
        pause(); driver.release(); activeMediaID = nil
        states[id, default: .init()].phase = .failed
    }
    private func receive(_ event: InlinePlaybackEvent) {
        if case .interrupted = event { pause(); return }
        guard let id = activeMediaID else { return }
        switch event {
        case .position(let seconds):
            guard seconds.isFinite, state(for: id).phase != .seeking else { return }
            states[id, default: .init()].position = min(state(for: id).duration ?? seconds, max(0, seconds))
        case .ended:
            guard state(for: id).phase == .playing else { return }
            driver.pause()
            states[id, default: .init()].position = state(for: id).duration ?? state(for: id).position
            states[id, default: .init()].phase = .ended
        case .failed: fail(id)
        case .interrupted: break
        }
    }
}

extension LocalVideoError: Equatable {}
