import AVKit

@MainActor
final class NativePlaybackEngine: PlaybackEngine {
    let player = AVPlayer()
    let controller = AVPlayerViewController()
    private(set) var state: PlaybackState = .idle
    private(set) var failureDetails: [String: String] = [:]
    var onChange: (() -> Void)?
    private var observations: [NSKeyValueObservation] = []
    private var endObserver: NSObjectProtocol?
    private var tick: Any?
    private var generation = UUID()
    private var tracedExternalPlayback: Bool?
    var elapsed: TimeInterval { player.currentTime().seconds.finiteOrZero }
    var duration: TimeInterval { (player.currentItem?.duration.seconds ?? 0).finiteOrZero }
    var externalPlaybackActive: Bool { player.isExternalPlaybackActive }
    var itemReadyForPlayback: Bool { player.currentItem?.status == .readyToPlay }

    init() {
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        controller.player = player
        controller.allowsPictureInPicturePlayback = false
        controller.updatesNowPlayingInfoCenter = false
    }

    func play(_ url: URL) {
        stop()
        failureDetails = [:]
        let id = generation
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        state = .opening
        observations = [
            item.observe(\.status, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.update(id) }
            },
            player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.update(id) }
            },
            player.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.update(id) }
            }
        ]
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                             object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == id else { return }
                self.state = .ended
                self.onChange?()
            }
        }
        tick = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard self?.generation == id else { return }
                self?.onChange?()
            }
        }
        controller.loadViewIfNeeded()
        onChange?()
        player.play()
    }

    func resume() {
        if state == .ended { player.seek(to: .zero) }
        player.play()
    }
    func pause() { player.pause() }
    func stop() {
        generation = UUID()
        tracedExternalPlayback = nil
        observations.removeAll()
        if let tick { player.removeTimeObserver(tick); self.tick = nil }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver); self.endObserver = nil }
        player.pause()
        player.replaceCurrentItem(with: nil)
        state = .idle
        onChange?()
    }

    private func update(_ id: UUID) {
        guard generation == id else { return }
        if tracedExternalPlayback != player.isExternalPlaybackActive {
            tracedExternalPlayback = player.isExternalPlaybackActive
            playbackTrace("native externalPlayback=\(player.isExternalPlaybackActive)")
        }
        if player.currentItem?.status == .failed {
            if state != .failed, let error = player.currentItem?.error as NSError? {
                failureDetails = ["domain": error.domain, "code": String(error.code)]
                playbackTrace("native failure domain=\(error.domain) code=\(error.code)")
                if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
                    failureDetails["underlyingDomain"] = underlying.domain
                    failureDetails["underlyingCode"] = String(underlying.code)
                    playbackTrace("native underlying domain=\(underlying.domain) code=\(underlying.code)")
                }
                if let event = player.currentItem?.errorLog()?.events.last {
                    failureDetails["logStatus"] = String(event.errorStatusCode)
                    failureDetails["logDomain"] = event.errorDomain
                }
            }
            state = .failed
        }
        else {
            switch player.timeControlStatus {
            case .playing: state = .playing
            case .waitingToPlayAtSpecifiedRate: state = .opening
            case .paused: state = player.currentItem?.status == .readyToPlay ? .paused : .opening
            @unknown default: state = .opening
            }
        }
        onChange?()
    }
}

private extension Double {
    var finiteOrZero: Double { isFinite ? max(0, self) : 0 }
}
