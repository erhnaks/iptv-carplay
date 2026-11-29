import AVKit
import UIKit

enum PlaybackState {
    case idle, opening, playing, paused, ended, failed
    var text: String {
        switch self {
        case .idle: String(localized: "player.idle")
        case .opening: String(localized: "player.opening")
        case .playing: String(localized: "player.playing")
        case .paused: String(localized: "player.paused")
        case .ended: String(localized: "player.ended")
        case .failed: String(localized: "player.failed")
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
    static let url = URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_4x3/bipbop_4x3_variant.m3u8")!
}
