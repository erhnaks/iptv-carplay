import UIKit
import VLCKitSPM

@MainActor
final class VLCPlaybackEngine: NSObject, @preconcurrency VLCMediaPlayerDelegate {
    private let player = VLCMediaPlayer()
    let videoView = UIView()
    private(set) var state: PlaybackState = .idle
    var onChange: (() -> Void)?
    var elapsed: TimeInterval { Double(player.time.intValue) / 1_000 }
    var duration: TimeInterval { Double(player.media?.length.intValue ?? 0) / 1_000 }

    override init() {
        super.init()
        videoView.backgroundColor = .black
        player.delegate = self
        // Keep provider URLs and tokens out of VLC diagnostic logs.
        VLCLibrary.shared().loggers = nil
    }

    func play(_ url: URL) {
        if player.media != nil { stop() }
        player.drawable = videoView
        player.media = VLCMedia(url: url)
        state = .opening
        onChange?()
        player.play()
    }

    func resume() { player.play() }
    func pause() { player.pause() }
    func stop() {
        player.stop()
        player.drawable = nil
        player.media = nil
        state = .idle
        onChange?()
    }

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        playbackTrace("vlc state=\(player.state.rawValue) playing=\(player.isPlaying) video=\(player.hasVideoOut) bytes=\(player.media?.statistics.readBytes ?? 0)")
        switch player.state {
        case .opening, .buffering: state = .opening
        case .playing: state = .playing
        case .paused: state = .paused
        case .ended: state = .ended
        case .error: state = .failed
        case .stopped: state = .idle
        case .esAdded:
            // Track discovery is a transient event, not a stopped transport.
            if player.isPlaying { state = .playing }
        @unknown default: break
        }
        onChange?()
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        if player.isPlaying { state = .playing }
        onChange?()
    }
}
