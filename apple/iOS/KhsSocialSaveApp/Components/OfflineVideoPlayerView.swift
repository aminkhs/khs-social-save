import AVFoundation
import AVKit
import SwiftUI
import KhsSocialSaveCore

/// Computes the true display aspect ratio (`width / height`) of a local video file,
/// respecting track rotation (`preferredTransform`) and clamped safely for mobile layouts.
enum VideoDimensionsHelper {
    static func aspectRatio(for url: URL) async -> CGFloat? {
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.loadTracks(withMediaType: .video),
              let track = tracks.first,
              let size = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform) else {
            return nil
        }
        let transformed = size.applying(transform)
        let w = abs(transformed.width)
        let h = abs(transformed.height)
        guard w > 10, h > 10 else { return nil }
        let ratio = w / h
        // Clamp between tall vertical (9:16 = 0.5625) and widescreen (16:9 = 1.778)
        return min(max(ratio, 0.5625), 16.0 / 9.0)
    }
}

/// Full-featured native AVPlayer view for Media Detail screen (supports loop & standard iOS fullscreen controls).
struct OfflineVideoPlayerView: UIViewControllerRepresentable {
    let url: URL
    let loop: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        context.coordinator.configure(controller: controller, url: url, loop: loop)
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        context.coordinator.configure(controller: uiViewController, url: url, loop: loop)
    }

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.teardown()
        uiViewController.player = nil
    }

    final class Coordinator {
        private var player: AVPlayer?
        private var currentURL: URL?
        private var endObserver: NSObjectProtocol?
        private var shouldLoop = true

        func configure(controller: AVPlayerViewController, url: URL, loop: Bool) {
            shouldLoop = loop
            guard currentURL != url else { return }
            teardown()
            currentURL = url

            DispatchQueue.global(qos: .userInitiated).async {
                let session = AVAudioSession.sharedInstance()
                try? session.setCategory(.playback, mode: .moviePlayback)
                try? session.setActive(true)
            }

            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            self.player = p
            controller.player = p

            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                guard let self, self.shouldLoop else { return }
                self.player?.seek(to: .zero)
                self.player?.play()
            }
            p.play()
        }

        func teardown() {
            if let endObserver {
                NotificationCenter.default.removeObserver(endObserver)
                self.endObserver = nil
            }
            player?.pause()
            player = nil
            currentURL = nil
        }

        deinit {
            teardown()
        }
    }
}

/// Lightweight inline AVPlayerLayer view for Instagram-style Timeline Feed autoplay.
struct InlineFeedVideoPlayerView: UIViewRepresentable {
    let url: URL
    let isPlaying: Bool
    let isMuted: Bool
    let loop: Bool
    var isWidescreen: Bool = false

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        context.coordinator.configure(view: view, url: url, isPlaying: isPlaying, isMuted: isMuted, loop: loop, isWidescreen: isWidescreen)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        context.coordinator.configure(view: uiView, url: url, isPlaying: isPlaying, isMuted: isMuted, loop: loop, isWidescreen: isWidescreen)
    }

    static func dismantleUIView(_ uiView: PlayerContainerUIView, coordinator: Coordinator) {
        coordinator.teardown()
        uiView.playerLayer.player = nil
    }

    final class PlayerContainerUIView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    final class Coordinator {
        private var player: AVPlayer?
        private var currentURL: URL?
        private var endObserver: NSObjectProtocol?
        private var shouldLoop = true

        func configure(view: PlayerContainerUIView, url: URL, isPlaying: Bool, isMuted: Bool, loop: Bool, isWidescreen: Bool) {
            shouldLoop = loop
            view.playerLayer.videoGravity = isWidescreen ? .resizeAspect : .resizeAspectFill
            if currentURL != url {
                teardown()
                currentURL = url
                let item = AVPlayerItem(url: url)
                let p = AVPlayer(playerItem: item)
                player = p
                view.playerLayer.player = p
                endObserver = NotificationCenter.default.addObserver(
                    forName: .AVPlayerItemDidPlayToEndTime,
                    object: item,
                    queue: .main
                ) { [weak self] _ in
                    guard let self, self.shouldLoop else { return }
                    self.player?.seek(to: .zero)
                    self.player?.play()
                }
            }
            player?.isMuted = isMuted
            if isPlaying {
                player?.play()
            } else {
                player?.pause()
            }
        }

        func teardown() {
            if let endObserver {
                NotificationCenter.default.removeObserver(endObserver)
                self.endObserver = nil
            }
            player?.pause()
            player = nil
            currentURL = nil
        }

        deinit { teardown() }
    }
}
