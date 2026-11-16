import AVFoundation
import Foundation
import Testing
@testable import DiaryOneInternal

@MainActor
struct Build2BPlaybackTests {
    @Test func localVideoAssetForbidsReferencesOutsideItsImportedContainer() throws {
        let asset = try LocalVideoAsset.make(URL(fileURLWithPath: "/isolated/imported.mp4"))
        #expect(asset.referenceRestrictions == .forbidAll)
        #expect(throws: LocalVideoError.unavailable) {
            _ = try LocalVideoAsset.make(URL(string: "https://example.invalid/video.mp4")!)
        }
    }

    private func media(_ id: String = "one", remote: Bool = false) -> MemoryMediaVM {
        MemoryMediaVM(id: id, kind: .originalVideo,
                      url: remote ? URL(string: "https://example.invalid/video.mp4") : URL(fileURLWithPath: "/isolated/\(id).mp4"),
                      captureLabel: nil, capturedByYou: false)
    }

    @Test func enteringAndMutingPosterDoNotPlayOrPrepare() {
        let driver = PlaybackSpy()
        let controller = InlinePlaybackController(driver: driver)
        controller.setVisibility(1, for: "one")
        #expect(controller.state(for: "one").phase == .poster)
        controller.toggleMute("one")
        #expect(controller.state(for: "one").muted)
        #expect(controller.state(for: "one").phase == .poster)
        #expect(driver.prepareCount == 0 && driver.playCount == 0)
        #expect(!InlinePlaybackController(driver: PlaybackSpy()).state(for: "one").muted)
    }

    @Test func switchingPausesFirstAndKeepsPerItemPositionAndMute() async {
        let driver = PlaybackSpy()
        let controller = InlinePlaybackController(driver: driver)
        for id in ["one", "two"] { controller.setVisibility(1, for: id) }
        await controller.play(media())
        #expect(driver.playCount == 1 && !driver.muted)
        driver.onEvent?(.position(12))
        controller.toggleMute("one")
        await controller.play(media("two"))
        #expect(controller.state(for: "one").phase == .paused)
        #expect(controller.state(for: "one").position == 12)
        #expect(controller.activeMediaID == "two")
        #expect(!driver.muted)
        await controller.play(media())
        #expect(driver.seekPositions.last == 12)
        #expect(driver.muted)
        #expect(driver.maxSimultaneousPlaying == 1)
    }

    @Test func endRequiresExplicitReplayAndDoesNotStartOtherMedia() async {
        let driver = PlaybackSpy()
        let controller = InlinePlaybackController(driver: driver)
        controller.setVisibility(1, for: "one")
        await controller.play(media())
        driver.onEvent?(.ended)
        #expect(controller.state(for: "one").phase == .ended)
        #expect(driver.playCount == 1)
        #expect(controller.state(for: "one").position == 84)
        await controller.play(media())
        #expect(driver.seekPositions.last == 0)
        #expect(driver.playCount == 2)
    }

    @Test func posterCanSeekWithoutPreparingOrPlayingAndKeepsThePosition() async {
        let driver = PlaybackSpy()
        let controller = InlinePlaybackController(driver: driver)
        controller.setVisibility(1, for: "one")
        controller.recordMeasuredDuration(84, for: "one")
        controller.beginSeek("one")
        controller.updateSeek(0.25, for: "one")
        await controller.finishSeek("one")
        #expect(controller.state(for: "one").phase == .paused)
        #expect(driver.prepareCount == 0 && driver.playCount == 0)
        await controller.play(media())
        #expect(driver.seekPositions.last == 21)
        controller.setVisibility(0, for: "one")
        controller.setVisibility(1, for: "one")
        controller.beginSeek("one")
        controller.setPageActive(false)
        #expect(controller.state(for: "one").phase == .paused)
        #expect(driver.playCount == 1)
    }

    @Test(arguments: ["hidden", "modal", "background", "interruption", "leave"])
    func environmentalPauseNeverAutomaticallyResumes(_ reason: String) async {
        let driver = PlaybackSpy()
        let controller = InlinePlaybackController(driver: driver)
        controller.setVisibility(1, for: "one")
        await controller.play(media())
        switch reason {
        case "hidden": controller.setVisibility(0.49, for: "one")
        case "modal", "background": controller.setPageActive(false)
        case "interruption": driver.onEvent?(.interrupted)
        default: controller.leavePage()
        }
        #expect(controller.state(for: "one").phase == .paused)
        #expect(!driver.playing)
        controller.setPageActive(true)
        controller.setVisibility(1, for: "one")
        #expect(driver.playCount == 1)
        await controller.play(media())
        #expect(driver.playCount == 2)
    }

    @Test func preparingIsSingleFlightAndLateCompletionCannotPlayAfterExit() async {
        let driver = PlaybackSpy()
        driver.suspendPreparation = true
        let controller = InlinePlaybackController(driver: driver)
        controller.setVisibility(1, for: "one")
        let preparing = Task { await controller.play(media()) }
        await driver.waitUntilPreparing()
        await controller.play(media())
        #expect(driver.prepareCount == 1)
        controller.leavePage()
        driver.finishPreparation()
        await preparing.value
        #expect(driver.playCount == 0)
        #expect(controller.activeMediaID == nil)
    }

    @Test func seekPausesAndResumesOnlyThePreviousPlayingIntent() async {
        let driver = PlaybackSpy()
        let controller = InlinePlaybackController(driver: driver)
        controller.setVisibility(1, for: "one")
        await controller.play(media())
        controller.beginSeek("one")
        #expect(!driver.playing)
        controller.updateSeek(0.5, for: "one")
        await controller.finishSeek("one")
        #expect(driver.seekPositions.last == 42)
        #expect(driver.playing)
        controller.pause()
        controller.beginSeek("one")
        controller.updateSeek(-10, for: "one")
        await controller.finishSeek("one")
        #expect(driver.seekPositions.last == 0)
        #expect(!driver.playing)
        controller.beginSeek("one")
        controller.updateSeek(10, for: "one")
        await controller.finishSeek("one")
        #expect(controller.state(for: "one").phase == .ended)
    }

    @Test func backgroundDuringSeekInvalidatesLateResume() async {
        let driver = PlaybackSpy()
        let controller = InlinePlaybackController(driver: driver)
        controller.setVisibility(1, for: "one")
        await controller.play(media())
        driver.suspendSeek = true
        controller.beginSeek("one")
        controller.updateSeek(0.5, for: "one")
        let seeking = Task { await controller.finishSeek("one") }
        await driver.waitUntilSeeking()
        controller.setPageActive(false)
        driver.finishSeek()
        await seeking.value
        controller.setPageActive(true)
        #expect(driver.playCount == 1 && !driver.playing)
    }

    @Test func failedSeekAndFullOffscreenReleaseResources() async {
        let driver = PlaybackSpy()
        let controller = InlinePlaybackController(driver: driver)
        controller.setVisibility(1, for: "one")
        await controller.play(media())
        driver.seekSucceeds = false
        controller.beginSeek("one")
        await controller.finishSeek("one")
        #expect(controller.state(for: "one").phase == .failed)
        #expect(controller.activeMediaID == nil)
        driver.seekSucceeds = true
        await controller.play(media())
        controller.setVisibility(0, for: "one")
        #expect(controller.activeMediaID == nil)
        #expect(driver.releaseCount > 0)
    }

    @Test(arguments: [0.0, -1, Double.infinity, Double.nan])
    func invalidDurationIsUnavailableNotInvented(_ duration: Double) async {
        let driver = PlaybackSpy()
        driver.duration = duration
        let controller = InlinePlaybackController(driver: driver)
        controller.setVisibility(1, for: "one")
        await controller.play(media())
        #expect(controller.state(for: "one").phase == .unavailable)
        #expect(controller.state(for: "one").duration == nil)
        #expect(driver.playCount == 0)
    }

    @Test func remoteAndMissingURLsAreRejectedBeforeAnyPlayback() async {
        let driver = PlaybackSpy()
        let controller = InlinePlaybackController(driver: driver)
        controller.setVisibility(1, for: "one")
        await controller.play(media(remote: true))
        #expect(driver.prepareCount == 0)
        #expect(controller.state(for: "one").phase == .unavailable)
        let native = LocalAVVideoDriver()
        await #expect(throws: LocalVideoError.unavailable) {
            _ = try await native.prepare(URL(string: "https://example.invalid/private.mp4")!)
        }
        await #expect(throws: LocalVideoError.unavailable) {
            _ = try await native.prepare(URL(fileURLWithPath: "/isolated/nonexistent-\(UUID()).mp4"))
        }
    }
}

@MainActor
private final class PlaybackSpy: InlineVideoDriver {
    var player: AVPlayer? { nil }
    var onEvent: ((InlinePlaybackEvent) -> Void)?
    var duration: Double = 84
    var prepareCount = 0, playCount = 0, releaseCount = 0, maxSimultaneousPlaying = 0
    var playing = false, muted = false
    var seekPositions: [Double] = []
    var seekSucceeds = true
    var suspendPreparation = false, suspendSeek = false
    private var preparation: CheckedContinuation<Double, Never>?
    private var seekCompletion: CheckedContinuation<Bool, Never>?
    private var prepareWaiter: CheckedContinuation<Void, Never>?
    private var seekWaiter: CheckedContinuation<Void, Never>?

    func prepare(_ url: URL) async throws -> Double {
        prepareCount += 1
        if !suspendPreparation { return duration }
        return await withCheckedContinuation {
            preparation = $0
            prepareWaiter?.resume(); prepareWaiter = nil
        }
    }
    func play() throws {
        maxSimultaneousPlaying = max(maxSimultaneousPlaying, playing ? 2 : 1)
        playing = true; playCount += 1
    }
    func pause() { playing = false }
    func seek(to seconds: Double) async -> Bool {
        seekPositions.append(seconds)
        if !suspendSeek { return seekSucceeds }
        return await withCheckedContinuation {
            seekCompletion = $0
            seekWaiter?.resume(); seekWaiter = nil
        }
    }
    func setMuted(_ value: Bool) { muted = value }
    func release() { playing = false; releaseCount += 1 }
    func waitUntilPreparing() async {
        if preparation != nil { return }
        await withCheckedContinuation { prepareWaiter = $0 }
    }
    func finishPreparation() { preparation?.resume(returning: duration); preparation = nil }
    func waitUntilSeeking() async {
        if seekCompletion != nil { return }
        await withCheckedContinuation { seekWaiter = $0 }
    }
    func finishSeek() { seekCompletion?.resume(returning: seekSucceeds); seekCompletion = nil }
}
