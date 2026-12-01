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
        player.onSeek = { [weak self] in self?.seekRequested($0) }
        return player
    }()
    let progress = WatchProgressModel()
    private var playTask: Task<Void, Never>?
    private var historyTicket: HistoryTicket?
    private var progressRequest: WatchProgressRequest?
    private var recordedRecent = false
    private var resumePosition: TimeInterval?
    private var resumeSubmitted = false
    private var restoringSeek = false
    private var lastProgress: WatchProgress?
    private var lastSavedProgress: WatchProgress?
    private var lastProgressWrite: TimeInterval = 0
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
            guard !active, let self, self.engine != nil || self.presented else { return }
            self.stop(reason: "subscriptionExpired")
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

    func play(url: URL, title: String, progress request: WatchProgressRequest? = nil, fromBeginning: Bool = false) {
        guard authorizePlayback(showPaywall: true) else { return }
        stop(reason: "replacePlayback")
        self.title = title
        state = .opening
        playTask = Task {
            var saved: WatchProgress?
            var readable = true
            var ticket: HistoryTicket?
            if let request {
                do {
                    let session = try await progress.beginPlayback(request)
                    saved = session.0; ticket = session.1
                }
                catch { readable = false }
            }
            guard !Task.isCancelled, authorizePlayback(showPaywall: true) else { return }
            // An unreadable history must not be overwritten by playback starting at zero.
            progressRequest = readable ? request : nil
            historyTicket = ticket
            resumePosition = fromBeginning ? nil : saved?.resumePosition
            resumeSubmitted = false
            lastProgress = saved
            lastSavedProgress = saved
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
            startAccessRefresh()
        }
    }

    private func startAccessRefresh() {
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
            if engine != nil || presented { stop(reason: "subscriptionRequired") }
            if showPaywall { SubscriptionStore.shared.paywallRequested = true }
            return false
        }
        return true
    }

    func stop(reason: String = "user") {
        playTask?.cancel(); playTask = nil
        checkpoint(force: true)
        historyTicket = nil; progressRequest = nil; resumePosition = nil; resumeSubmitted = false; restoringSeek = false
        recordedRecent = false
        lastProgress = nil; lastSavedProgress = nil; lastProgressWrite = 0
        subscriptionRefresh?.cancel()
        subscriptionRefresh = nil
        guard let previous = engine else {
            state = .idle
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
        guard let engine else { stop(reason: "backgroundBeforeStart"); return }
        engine.pause()
        checkpoint(force: true)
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

    private func seekRequested(_ target: TimeInterval) {
        guard !restoringSeek, let request = progressRequest, let engine else { return }
        // Explicit intent survives even if VLC immediately acknowledges zero or a nearby timestamp.
        resumePosition = nil
        lastProgress = WatchProgress.recording(position: target, duration: engine.duration,
                                               request: request, intentionalSeek: true)
        checkpoint(force: engine.state == .paused)
    }

    private func restoreProgressIfReady(_ engine: VLCPlaybackEngine) {
        guard let target = resumePosition else { return }
        if resumeSubmitted {
            // Do not replace saved history with VLC's opening clock or an unacknowledged seek.
            if engine.controls.seekTarget == nil, abs(engine.elapsed - target) < 3 {
                resumePosition = nil
            }
        } else if engine.controls.canSeek, engine.state == .playing || engine.state == .paused {
            resumeSubmitted = true
            let clamped = min(target, max(0, engine.duration - 1))
            resumePosition = clamped
            restoringSeek = true
            defer { restoringSeek = false }
            engine.seek(to: clamped)
        }
    }

    private func checkpoint(force: Bool) {
        guard let request = progressRequest, let engine, let ticket = historyTicket else { return }
        if resumePosition == nil, engine.controls.canSeek,
           engine.state == .playing || engine.state == .paused,
           let sample = WatchProgress.recording(position: engine.controls.seekTarget ?? engine.elapsed,
                                                duration: engine.duration, request: request,
                                                intentionalSeek: engine.controls.seekTarget != nil) {
            lastProgress = sample
        }
        if engine.state == .ended, resumePosition == nil, let last = lastProgress, last.fraction >= 0.9 {
            lastProgress = WatchProgress.recording(position: last.duration, duration: last.duration, request: request)
        }
        guard let lastProgress, lastProgress != lastSavedProgress else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard force || now - lastProgressWrite >= 15 else { return }
        // No writes for startup/failure before any new valid clock has been observed.
        guard resumePosition == nil else { return }
        progress.save(lastProgress, request: request, ticket: ticket)
        lastSavedProgress = lastProgress; lastProgressWrite = now
    }

    private func update() {
        guard let engine else { return }
        if engine.state == .playing, !recordedRecent, let request = progressRequest, let ticket = historyTicket {
            recordedRecent = true
            progress.recordRecent(request, ticket: ticket)
        }
        let stateChanged = state != engine.state
        restoreProgressIfReady(engine)
        let boundary = stateChanged && (engine.state == .paused || engine.state == .ended || engine.state == .failed)
        checkpoint(force: boundary || (engine.state == .paused && engine.controls.seekTarget != nil))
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
