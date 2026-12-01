import AVFoundation
import Combine
import MediaPlayer

@MainActor
final class PlaybackCoordinator: ObservableObject {
    @Published private(set) var title = ""
    @Published private(set) var state: PlaybackState = .idle
    @Published var presented = false
    private(set) lazy var vlc: VLCPlaybackEngine = {
        let player = VLCPlaybackEngine()
        player.onChange = { [weak self] in self?.update() }
        return player
    }()
    private var lastTraceState: PlaybackState?
    private var lastNowPlayingSecond: TimeInterval?
    private var lastNowPlayingDuration: TimeInterval?
    private var engine: VLCPlaybackEngine?
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    private var notifications: [NSObjectProtocol] = []
    private var subscriptionObservation: AnyCancellable?
    private var subscriptionRefresh: Task<Void, Never>?

    init() {
        subscriptionObservation = SubscriptionStore.shared.$hasPro.removeDuplicates().sink { [weak self] active in
            guard !active, self?.engine != nil else { return }
            self?.stop(reason: "subscriptionExpired")
        }
        let center = NotificationCenter.default
        notifications.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor in
                // Pause if headphones disconnect; don't unexpectedly play on the phone speaker.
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

    func play(url: URL, title: String) {
        guard authorizePlayback(showPaywall: true) else { return }
        stop(reason: "replacePlayback")
        self.title = title
        engine = vlc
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
        subscriptionRefresh = Task {
            // Refresh access during long playback sessions.
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(300)) }
                catch { return }
                await SubscriptionStore.shared.refreshAccess()
            }
        }
    }

    func toggle() {
        if state == .playing || state == .opening { engine?.pause() }
        else if authorizePlayback(showPaywall: true) { engine?.resume() }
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
        guard let previous = engine else {
            if presented { presented = false }
            return
        }
        playbackTrace("stop reason=\(reason)")
        engine = nil
        previous.stop()
        for (command, target) in remoteTargets { command.removeTarget(target) }
        remoteTargets.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        lastNowPlayingSecond = nil
        lastNowPlayingDuration = nil
        if state != .idle { state = .idle }
        if presented { presented = false }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func phoneDismissed() {
        stop(reason: "phoneDismissed")
    }

    func phoneBackgrounded() {
        engine?.pause()
    }

    var failureMessage: String {
        String(localized: "Close the player and try again. Check your connection, provider access, and stream format.")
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
        let stateChanged = state != engine.state
        if stateChanged { state = engine.state }
        if lastTraceState != state {
            playbackTrace("state=\(state)")
            lastTraceState = state
        }
        let elapsed = engine.elapsed, duration = engine.duration
        let second = elapsed.rounded(.down)
        // The system advances its own playback clock between updates.
        // State/duration changes still publish immediately, including Pause and resume.
        guard stateChanged || second != lastNowPlayingSecond || duration != lastNowPlayingDuration else { return }
        lastNowPlayingSecond = second
        lastNowPlayingDuration = duration
        var info: [String: Any] = [MPMediaItemPropertyTitle: title,
                                  MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
                                  MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
                                  MPNowPlayingInfoPropertyPlaybackRate: state == .playing ? 1.0 : 0.0]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
