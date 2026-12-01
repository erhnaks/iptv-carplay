import UIKit
import Combine
import VLCKitSPM

struct PlaybackTrack: Identifiable, Equatable {
    let id: Int32
    let name: String
}

struct PlaybackControls: Equatable {
    var elapsed: TimeInterval = 0
    var duration: TimeInterval = 0
    var canSeek = false
    var seekTarget: TimeInterval?
    var audio: [PlaybackTrack] = []
    var subtitles: [PlaybackTrack] = []
    var selectedAudio: Int32 = -1
    var selectedSubtitle: Int32 = -1
}

@MainActor
final class VLCPlaybackEngine: NSObject, ObservableObject, @preconcurrency VLCMediaPlayerDelegate {
    private let player = VLCMediaPlayer()
    let videoView = UIView()
    private(set) var state: PlaybackState = .idle
    @Published private(set) var controls = PlaybackControls()
    private var wantsToPlay = false
    private var pendingSeek: (target: TimeInterval, deadline: TimeInterval)?
    var onChange: (() -> Void)?
    var onSeek: ((TimeInterval) -> Void)?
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
        wantsToPlay = true
        state = .opening
        onChange?()
        player.play()
    }

    func seek(to target: TimeInterval) {
        guard player.isSeekable, duration.isFinite, duration > 0, target.isFinite else { return }
        let target = min(max(0, target), duration)
        pendingSeek = (target, ProcessInfo.processInfo.systemUptime + 5)
        playbackTrace("seek target=\(target) elapsed=\(elapsed) duration=\(duration) wantsPlay=\(wantsToPlay)")
        // Send the requested timestamp, avoiding percentage rounding and the
        // demuxer's interpretation of a normalized byte/position seek.
        player.time = VLCTime(number: NSNumber(value: Int64((target * 1_000).rounded())))
        publishControls()
        onSeek?(target)
        onChange?()
    }

    func skip(by interval: TimeInterval) {
        guard interval.isFinite else { return }
        seek(to: seekPosition + interval)
    }

    func selectAudio(_ id: Int32) {
        guard controls.audio.contains(where: { $0.id == id }) else { return }
        player.currentAudioTrackIndex = id
        publishControls()
    }

    func selectSubtitle(_ id: Int32) {
        guard id == -1 || controls.subtitles.contains(where: { $0.id == id }) else { return }
        player.currentVideoSubTitleIndex = id
        publishControls()
    }

    private var seekPosition: TimeInterval {
        reconcilePendingSeek()
        return pendingSeek?.target ?? max(0, elapsed)
    }

    private func reconcilePendingSeek() {
        guard let pendingSeek else { return }
        // VLC's public clock is event-cached and may remain at the old time
        // while paused. Keep the requested paused position separate from that
        // clock until a native acknowledgement, resume timeout or terminal state.
        if abs(elapsed - pendingSeek.target) <= 1 ||
           (wantsToPlay && ProcessInfo.processInfo.systemUptime >= pendingSeek.deadline) {
            self.pendingSeek = nil
        }
    }

    private func tracks(indexes: [Any]?, names: [Any]?) -> [PlaybackTrack] {
        zip(indexes ?? [], names ?? []).compactMap { index, name in
            guard let index = index as? NSNumber, let name = name as? String,
                  index.int32Value >= 0 else { return nil }
            return PlaybackTrack(id: index.int32Value, name: name)
        }
    }

    private func publishControls() {
        reconcilePendingSeek()
        let duration = self.duration.isFinite ? max(0, self.duration) : 0
        let next = PlaybackControls(
            elapsed: max(0, elapsed).rounded(.down), duration: duration,
            canSeek: player.isSeekable && duration.isFinite && duration > 0,
            seekTarget: pendingSeek?.target,
            audio: tracks(indexes: player.audioTrackIndexes, names: player.audioTrackNames),
            subtitles: tracks(indexes: player.videoSubTitlesIndexes, names: player.videoSubTitlesNames),
            selectedAudio: player.currentAudioTrackIndex,
            selectedSubtitle: player.currentVideoSubTitleIndex)
        if next != controls { controls = next }
    }

    func resume() {
        wantsToPlay = true
        if let pendingSeek { self.pendingSeek = (pendingSeek.target, ProcessInfo.processInfo.systemUptime + 5) }
        player.play()
    }
    func pause() {
        wantsToPlay = false
        player.pause()
        state = .paused
        publishControls()
        onChange?()
    }
    func stop() {
        wantsToPlay = false
        pendingSeek = nil
        player.stop()
        player.drawable = nil
        player.media = nil
        state = .idle
        controls = PlaybackControls()
        onChange?()
    }

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        playbackTrace("vlc state=\(player.state.rawValue) playing=\(player.isPlaying) video=\(player.hasVideoOut) elapsed=\(elapsed) duration=\(duration) seekable=\(player.isSeekable) bytes=\(player.media?.statistics.readBytes ?? 0)")
        switch player.state {
        case .opening, .buffering: state = wantsToPlay ? .opening : .paused
        case .playing: state = wantsToPlay ? .playing : .paused
        case .paused: state = .paused
        case .ended: pendingSeek = nil; state = .ended
        case .error: pendingSeek = nil; state = .failed
        case .stopped:
            pendingSeek = nil
            // VLC may follow its end/error event with stopped. Keep that useful
            // outcome until a new play, rather than overwriting it with idle.
            if state != .ended && state != .failed { state = .idle }
        case .esAdded:
            // Track discovery is a transient event, not a stopped transport.
            if player.isPlaying { state = wantsToPlay ? .playing : .paused }
        @unknown default: break
        }
        publishControls()
        onChange?()
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        if player.isPlaying { state = wantsToPlay ? .playing : .paused }
        publishControls()
        onChange?()
    }
}
