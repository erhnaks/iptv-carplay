import Foundation

enum PlaybackState {
    case idle, opening, playing, paused, ended, failed
    var text: String {
        switch self {
        case .idle: String(localized: "Stopped")
        case .opening: String(localized: "Opening stream…")
        case .playing: String(localized: "Playing")
        case .paused: String(localized: "Paused")
        case .ended: String(localized: "Ended")
        case .failed: String(localized: "Playback failed")
        }
    }
}

/// Playback controls shared by the player and media commands.
@MainActor
protocol PlaybackEngine: AnyObject {
    var state: PlaybackState { get }
    var onChange: (() -> Void)? { get set }
    var elapsed: TimeInterval { get }
    var duration: TimeInterval { get }
    func play(_ url: URL)
    func resume()
    func pause()
    func stop()
}

// Development diagnostics intentionally omit URLs, titles, credentials, and metadata.
func playbackTrace(_ message: @autoclosure () -> String) {
    #if DEBUG
    print("[HarborPlayback] " + message())
    #endif
}
