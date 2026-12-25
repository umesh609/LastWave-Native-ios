import AVFoundation
import Combine
import SwiftUI
import UIKit

// MARK: - Muted Looping Canvas Video

/// SwiftUI wrapper that renders a Spotify/Apple Music Canvas video as a muted,
/// seamlessly looping backdrop using `AVQueuePlayer` + `AVPlayerLooper`.
/// Playback automatically pauses when the app is backgrounded or when `isEnabled` is false.
struct CanvasVideoView: View {
    let url: URL
    var isEnabled: Bool = true

    @Environment(\.scenePhase) private var scenePhase
    @State private var isForeground = true

    var body: some View {
        let shouldPlay = isEnabled && isForeground && scenePhase == .active
        LoopingPlayerView(url: url, isPlaying: shouldPlay)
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
    let isPlaying: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.playerLayer.videoGravity = .resizeAspectFill
        context.coordinator.configure(url: url, in: view)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.currentURL != url {
            coordinator.configure(url: url, in: uiView)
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
        var currentURL: URL?

        func configure(url: URL, in view: PlayerContainerView) {
            teardown()
            currentURL = url
            let asset = AVURLAsset(url: url)
            let item = AVPlayerItem(asset: asset)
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
            player?.pause()
            looper?.disableLooping()
            looper = nil
            player = nil
            currentURL = nil
        }
    }
}

/// UIView backed directly by `AVPlayerLayer` (more efficient than a sublayer).
final class PlayerContainerView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        // Safe: `layerClass` is fixed to AVPlayerLayer.
        layer as! AVPlayerLayer
    }
}
