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

// Development diagnostics intentionally omit URLs, titles, credentials, and metadata.
func playbackTrace(_ message: @autoclosure () -> String) {
    #if DEBUG
    print("[HarborPlayback] " + message())
    fflush(stdout)
    #else
    if ProcessInfo.processInfo.environment["HARBOR_PLAYBACK_DIAGNOSTICS"] == "1" {
        print("[HarborPlayback] " + message())
        fflush(stdout)
    }
    #endif
}
