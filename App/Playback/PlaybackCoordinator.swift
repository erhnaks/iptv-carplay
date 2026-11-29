import AVKit
import Combine
import MediaPlayer
import SwiftUI

@MainActor
final class PlaybackCoordinator: ObservableObject {
    enum Engine { case vlc, native, compatibility }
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
    let compatibility: CompatibilityPlaybackEngine
    private var lastTraceState: PlaybackState?
    private var engine: (any PlaybackEngine)?
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    private var notifications: [NSObjectProtocol] = []
    private var subscriptionObservation: AnyCancellable?
    private var subscriptionRefresh: Task<Void, Never>?
    var onChange: (() -> Void)?

    init() {
        compatibility = CompatibilityPlaybackEngine(output: native)
        subscriptionObservation = SubscriptionStore.shared.$hasPro.removeDuplicates().sink { [weak self] active in
            guard !active, self?.engine != nil else { return }
            self?.stop(reason: "subscriptionExpired")
        }
        vlc.onChange = { [weak self] in self?.update() }
        compatibility.onChange = { [weak self] in self?.update() }
        native.onChange = { [weak self] in
            self?.compatibility.outputChanged()
            self?.update()
        }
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

    func play(url: URL, title: String, using kind: Engine, destination: Destination = .phone,
              preferredNativeURL: URL? = nil) {
        guard authorizePlayback(showPaywall: destination == .phone) else { return }
        guard destination != .car || (carConnected && carSupportsVideo) else { return }
        let requestedAt = ProcessInfo.processInfo.systemUptime
        playbackTrace("play engine=\(kind) destination=\(destination) connected=\(carConnected) video=\(carSupportsVideo) publicSample=\(url == DiagnosticSample.url)")
        stop(reason: "replacePlayback")
        self.title = title
        self.engineKind = kind
        self.destination = destination
        switch kind {
        case .vlc: engine = vlc
        case .native: engine = native
        case .compatibility: engine = compatibility
        }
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
        compatibility.preferredNativeURL = preferredNativeURL
        compatibility.startupRequestedAt = kind == .compatibility ? requestedAt : nil
        engine?.play(url)
        presented = true
        subscriptionRefresh = Task {
            // Refresh during long sessions too, including background CarPlay playback.
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(300)) }
                catch { return }
                await SubscriptionStore.shared.refreshAccess()
            }
        }
    }

    func toggle() {
        if state == .playing || state == .opening { engine?.pause() }
        else if authorizePlayback(showPaywall: destination == .phone) { engine?.resume() }
    }

    private func authorizePlayback(showPaywall: Bool) -> Bool {
        guard SubscriptionStore.shared.canPlay else {
            if engine != nil { stop(reason: "subscriptionRequired") }
            if showPaywall { SubscriptionStore.shared.paywallRequested = true }
            return false
        }
        return true
    }

    func stop(reason: String = "user") {
        subscriptionRefresh?.cancel()
        subscriptionRefresh = nil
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

    var failureMessage: String {
        if engineKind == .compatibility, !compatibility.message.isEmpty { return compatibility.message }
        if engineKind == .vlc {
            return String(localized: "Close the player and try again. Check your connection, provider access, and stream format.")
        }
        return String(localized: "Native playback could not open this stream. Try an on-iPhone playback mode or another stream.")
    }

    private func installRemoteCommands() {
        let commands = MPRemoteCommandCenter.shared()
        for command in [commands.playCommand, commands.pauseCommand, commands.togglePlayPauseCommand, commands.stopCommand] {
            let target = command.addTarget { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if command === commands.playCommand {
                        if self.authorizePlayback(showPaywall: false) { self.engine?.resume() }
                    }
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
        externalPlaybackActive = engineKind != .vlc && native.externalPlaybackActive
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
