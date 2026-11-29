import AVKit
import MediaPlayer
import SwiftUI

@MainActor
final class PlaybackCoordinator: ObservableObject {
    enum Engine { case vlc, native }
    enum Destination { case phone, car }
    @Published private(set) var title = ""
    @Published private(set) var state: PlaybackState = .idle
    @Published private(set) var engineKind: Engine = .vlc
    @Published private(set) var destination: Destination = .phone
    @Published private(set) var routeSummary = ""
    @Published private(set) var externalPlaybackActive = false
    @Published private(set) var localVideo = false
    @Published var presented = false
    @Published var carConnected = false
    @Published var carSupportsVideo = false
    let vlc = VLCPlaybackEngine()
    let native = NativePlaybackEngine()
    private var lastTraceState: PlaybackState?
    private var engine: (any PlaybackEngine)?
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    private var notifications: [NSObjectProtocol] = []
    var onChange: (() -> Void)?

    init() {
        vlc.onChange = { [weak self] in self?.update() }
        native.onChange = { [weak self] in self?.update() }
        let center = NotificationCenter.default
        notifications.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor in
                // Pause if headphones or a receiver disappear; don't unexpectedly play on the phone speaker.
                playbackTrace("audio route change reason=\(raw ?? 0)")
                if raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.engine?.pause() }
                self?.update()
            }
        })
        notifications.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor in
                playbackTrace("audio interruption type=\(raw ?? 0)")
                if raw == AVAudioSession.InterruptionType.began.rawValue { self?.engine?.pause() }
            }
        })
    }

    func play(url: URL, title: String, using kind: Engine, destination: Destination = .phone) {
        guard destination != .car || (carConnected && carSupportsVideo) else { return }
        playbackTrace("play engine=\(kind) destination=\(destination) connected=\(carConnected) video=\(carSupportsVideo) publicSample=\(url == DiagnosticSample.url)")
        stop(reason: "replacePlayback")
        self.title = title
        self.engineKind = kind
        self.destination = destination
        engine = kind == .vlc ? vlc : native
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo)
            try audio.setActive(true)
        } catch {
            let failure = error as NSError
            playbackTrace("audio session failed domain=\(failure.domain) code=\(failure.code)")
            state = .failed
            presented = true
            return
        }
        installRemoteCommands()
        engine?.play(url)
        presented = true
    }

    func toggle() {
        if state == .playing || state == .opening { engine?.pause() }
        else { engine?.resume() }
    }

    func stop(reason: String = "user") {
        playbackTrace("stop reason=\(reason) engine=\(engineKind) destination=\(destination)")
        let previous = engine
        engine = nil
        previous?.stop()
        for (command, target) in remoteTargets { command.removeTarget(target) }
        remoteTargets.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        state = .idle
        externalPlaybackActive = false
        localVideo = false
        presented = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        onChange?()
    }

    func phoneDismissed() {
        if destination == .phone { stop(reason: "phoneDismissed") }
    }

    func phoneBackgrounded() {
        if destination == .phone { engine?.pause() }
    }

    private func installRemoteCommands() {
        let commands = MPRemoteCommandCenter.shared()
        for command in [commands.playCommand, commands.pauseCommand, commands.togglePlayPauseCommand, commands.stopCommand] {
            let target = command.addTarget { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if command === commands.playCommand { self.engine?.resume() }
                    else if command === commands.pauseCommand { self.engine?.pause() }
                    else if command === commands.stopCommand { self.stop(reason: "remoteStop") }
                    else { self.toggle() }
                }
                return .success
            }
            remoteTargets.append((command, target))
        }
    }

    private func update() {
        guard let engine else { return }
        state = engine.state
        if lastTraceState != state {
            playbackTrace("state=\(state) engine=\(engineKind) destination=\(destination)")
            lastTraceState = state
        }
        externalPlaybackActive = engineKind == .native && native.externalPlaybackActive
        localVideo = engineKind == .vlc && vlc.hasLocalVideo
        // Port types are diagnostic signals only, never proof of receiver picture or sound.
        routeSummary = AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ", ")
        var info: [String: Any] = [MPMediaItemPropertyTitle: title,
                                  MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
                                  MPNowPlayingInfoPropertyElapsedPlaybackTime: engine.elapsed,
                                  MPNowPlayingInfoPropertyPlaybackRate: state == .playing ? 1.0 : 0.0]
        if engine.duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = engine.duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        onChange?()
    }
}
