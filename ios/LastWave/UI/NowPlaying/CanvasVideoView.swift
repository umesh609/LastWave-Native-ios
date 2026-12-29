import AVFoundation
import SwiftUI
import UIKit

// MARK: - Muted Looping Canvas Video

/// SwiftUI wrapper that renders a Spotify/Apple Music Canvas video as a muted,
/// seamlessly looping backdrop using `AVQueuePlayer` + `AVPlayerLooper`.
/// Automatically pauses when backgrounded or disabled, swaps to `fallbackURL` on failure,
/// and notifies `onReady` once the first frame is ready for display.
struct CanvasVideoView: View {
    let url: URL
    var isEnabled: Bool = true
    var fallbackURL: URL? = nil
    var onReady: (@MainActor () -> Void)? = nil

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isForeground = true

    var body: some View {
        let shouldPlay = isEnabled && isForeground && scenePhase == .active && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        LoopingPlayerView(
            url: url,
            fallbackURL: fallbackURL,
            isPlaying: shouldPlay,
            onReady: onReady
        )
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            isForeground = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            isForeground = true
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct LoopingPlayerView: UIViewRepresentable {
    let url: URL
    var fallbackURL: URL? = nil
    let isPlaying: Bool
    var onReady: (@MainActor () -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.playerLayer.videoGravity = .resizeAspectFill
        context.coordinator.configure(url: url, fallbackURL: fallbackURL, in: view, onReady: onReady)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onReady = onReady
        if coordinator.currentPrimaryURL != url || coordinator.currentFallbackURL != fallbackURL {
            coordinator.configure(url: url, fallbackURL: fallbackURL, in: uiView, onReady: onReady)
        }
        coordinator.setPlaying(isPlaying)
    }

    static func dismantleUIView(_ uiView: PlayerContainerView, coordinator: Coordinator) {
        uiView.playerLayer.player = nil
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator {
        private var player: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private var readinessObservation: NSKeyValueObservation?
        private var statusObservation: NSKeyValueObservation?
        private weak var attachedView: PlayerContainerView?
        private var usingFallback = false
        var currentPrimaryURL: URL?
        var currentFallbackURL: URL?
        var onReady: (@MainActor () -> Void)?

        func configure(url: URL, fallbackURL: URL?, in view: PlayerContainerView, onReady: (@MainActor () -> Void)?) {
            teardown()
            self.attachedView = view
            self.currentPrimaryURL = url
            self.currentFallbackURL = fallbackURL
            self.onReady = onReady
            self.usingFallback = false
            startStream(url: url, in: view)
        }

        private func startStream(url: URL, in view: PlayerContainerView) {
            readinessObservation?.invalidate()
            statusObservation?.invalidate()
            player?.pause()
            looper?.disableLooping()

            let asset = AVURLAsset(url: url)
            let item = AVPlayerItem(asset: asset)
            item.preferredPeakBitRate = 3_000_000
            let queuePlayer = AVQueuePlayer()
            queuePlayer.isMuted = true
            queuePlayer.actionAtItemEnd = .advance
            queuePlayer.automaticallyWaitsToMinimizeStalling = false
            queuePlayer.preventsDisplaySleepDuringVideoPlayback = false
            let createdLooper = AVPlayerLooper(player: queuePlayer, templateItem: item)

            view.playerLayer.player = queuePlayer
            view.playerLayer.videoGravity = .resizeAspectFill
            self.player = queuePlayer
            self.looper = createdLooper

            readinessObservation = view.playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                let ready = layer.isReadyForDisplay
                guard ready else { return }
                Task { @MainActor [weak self] in
                    self?.onReady?()
                }
            }

            statusObservation = createdLooper.observe(\.status, options: [.new]) { [weak self] observed, _ in
                guard observed.status == .failed else { return }
                Task { @MainActor [weak self] in
                    guard let self, !self.usingFallback, let fallback = self.currentFallbackURL, let view = self.attachedView else { return }
                    self.usingFallback = true
                    self.startStream(url: fallback, in: view)
                }
            }
        }

        func setPlaying(_ playing: Bool) {
            guard let player else { return }
            if playing {
                if player.rate == 0 {
                    player.play()
                }
            } else if player.rate != 0 {
                player.pause()
            }
        }

        func teardown() {
            readinessObservation?.invalidate()
            readinessObservation = nil
            statusObservation?.invalidate()
            statusObservation = nil
            player?.pause()
            looper?.disableLooping()
            looper = nil
            player = nil
            attachedView = nil
            currentPrimaryURL = nil
            currentFallbackURL = nil
        }
    }
}

/// UIView backed directly by `AVPlayerLayer` (more efficient than a sublayer).
final class PlayerContainerView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}