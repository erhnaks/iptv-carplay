import AVKit
import UIKit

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

/// The phone decoder is replaceable; this interface makes no claim about receiver delivery.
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

enum DiagnosticSample {
    // Current control published on Apple's HTTP Live Streaming examples page.
    static let url = URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_adv_example_hevc/master.m3u8")!
}

// Development diagnostics intentionally omit URLs, titles, credentials, and metadata.
func playbackTrace(_ message: @autoclosure () -> String) {
    #if DEBUG
    print("[HarborPlayback] " + message())
    #endif
}
