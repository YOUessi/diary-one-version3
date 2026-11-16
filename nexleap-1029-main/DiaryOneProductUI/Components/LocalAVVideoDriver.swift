import AVFoundation
import UIKit
import SwiftUI

/// Local-only adapter. No AVPlayer is created from a remote URL, no background/PiP session.
@MainActor
final class LocalAVVideoDriver: InlineVideoDriver {
    let nativePlayer = AVPlayer()
    var player: AVPlayer? { nativePlayer }
    var onEvent: ((InlinePlaybackEvent) -> Void)?
    private var generation = 0
    private var loadingAsset: AVURLAsset?
    private var itemObservers: [NSObjectProtocol] = []
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var statusObserver: NSKeyValueObservation?
    private var timeObserver: Any?

    init() {
        nativePlayer.actionAtItemEnd = .pause
        nativePlayer.allowsExternalPlayback = false
        timeObserver = nativePlayer.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, self.nativePlayer.currentItem != nil else { return }
                self.onEvent?(.position(self.nativePlayer.currentTime().seconds))
            }
        }
        let center = NotificationCenter.default
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
            lifecycleObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.onEvent?(.interrupted) }
            })
        }
        lifecycleObservers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
            let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor [weak self] in self?.onEvent?(.interrupted) }
        })
        lifecycleObservers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
            let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            Task { @MainActor [weak self] in self?.onEvent?(.interrupted) }
        })
    }

    func prepare(_ url: URL) async throws -> Double {
        guard url.isFileURL, FileManager.default.isReadableFile(atPath: url.path) else {
            throw LocalVideoError.unavailable
        }
        generation += 1
        let token = generation
        let asset = try LocalVideoAsset.make(url)
        loadingAsset = asset
        let playable = try await asset.load(.isPlayable)
        let duration = try await asset.load(.duration).seconds
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard token == generation else { throw LocalVideoError.cancelled }
        guard playable, !tracks.isEmpty else { throw LocalVideoError.unsupported }
        guard duration.isFinite, duration > 0 else { throw LocalVideoError.unavailable }
        let item = AVPlayerItem(asset: asset)
        clearItemObservers()
        nativePlayer.replaceCurrentItem(with: item)
        loadingAsset = nil
        let center = NotificationCenter.default
        for (name, event) in [(AVPlayerItem.didPlayToEndTimeNotification, InlinePlaybackEvent.ended),
                              (AVPlayerItem.failedToPlayToEndTimeNotification, InlinePlaybackEvent.failed)] {
            itemObservers.append(center.addObserver(forName: name, object: item, queue: .main) { [weak self, weak item] _ in
                Task { @MainActor [weak self, weak item] in
                    guard let self, let item, self.nativePlayer.currentItem === item else { return }
                    self.onEvent?(event)
                }
            })
        }
        statusObserver = item.observe(\.status, options: [.new]) { [weak self, weak item] _, _ in
            Task { @MainActor [weak self, weak item] in
                guard let self, let item, self.nativePlayer.currentItem === item, item.status == .failed else { return }
                self.onEvent?(.failed)
            }
        }
        return duration
    }

    func play() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .moviePlayback, options: [])
        try session.setActive(true)
        nativePlayer.play()
    }
    func pause() {
        nativePlayer.pause()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    func setMuted(_ muted: Bool) { nativePlayer.isMuted = muted }
    func seek(to seconds: Double) async -> Bool {
        guard seconds.isFinite, nativePlayer.currentItem != nil else { return false }
        return await nativePlayer.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600),
                                       toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func release() {
        generation += 1
        loadingAsset?.cancelLoading()
        loadingAsset = nil
        nativePlayer.pause()
        nativePlayer.currentItem?.cancelPendingSeeks()
        nativePlayer.replaceCurrentItem(with: nil)
        clearItemObservers()
    }
    private func clearItemObservers() {
        statusObserver = nil
        for observer in itemObservers { NotificationCenter.default.removeObserver(observer) }
        itemObservers = []
    }
    deinit {
        nativePlayer.pause()
        if let timeObserver { nativePlayer.removeTimeObserver(timeObserver) }
        for observer in itemObservers + lifecycleObservers { NotificationCenter.default.removeObserver(observer) }
    }
}

struct InlineAVPlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> PlayerLayerView { PlayerLayerView() }
    func updateUIView(_ view: PlayerLayerView, context: Context) {
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
    }
    static func dismantleUIView(_ view: PlayerLayerView, coordinator: ()) { view.playerLayer.player = nil }
    final class PlayerLayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        override init(frame: CGRect) {
            super.init(frame: frame)
            playerLayer.videoGravity = .resizeAspect
            backgroundColor = .clear
            clipsToBounds = true
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    }
}
