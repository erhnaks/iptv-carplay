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
    private var pendingSeek: (target: TimeInterval, deadline: TimeInterval)?
    var onChange: (() -> Void)?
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
        state = .opening
        onChange?()
        player.play()
    }

    func seek(to target: TimeInterval) {
        guard player.isSeekable, duration.isFinite, duration > 0, target.isFinite else { return }
        let target = min(max(0, target), duration)
        pendingSeek = (target, ProcessInfo.processInfo.systemUptime + 1)
        player.position = Float(target / duration)
        publishControls()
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
        if let pendingSeek {
            if ProcessInfo.processInfo.systemUptime < pendingSeek.deadline,
               abs(elapsed - pendingSeek.target) > 1 { return pendingSeek.target }
            self.pendingSeek = nil
        }
        return max(0, elapsed)
    }

    private func tracks(indexes: [Any]?, names: [Any]?) -> [PlaybackTrack] {
        zip(indexes ?? [], names ?? []).compactMap { index, name in
            guard let index = index as? NSNumber, let name = name as? String,
                  index.int32Value >= 0 else { return nil }
            return PlaybackTrack(id: index.int32Value, name: name)
        }
    }

    private func publishControls() {
        let duration = self.duration.isFinite ? max(0, self.duration) : 0
        let next = PlaybackControls(
            elapsed: seekPosition.rounded(.down), duration: duration,
            canSeek: player.isSeekable && duration.isFinite && duration > 0,
            audio: tracks(indexes: player.audioTrackIndexes, names: player.audioTrackNames),
            subtitles: tracks(indexes: player.videoSubTitlesIndexes, names: player.videoSubTitlesNames),
            selectedAudio: player.currentAudioTrackIndex,
            selectedSubtitle: player.currentVideoSubTitleIndex)
        if next != controls { controls = next }
    }

    func resume() { player.play() }
    func pause() { player.pause() }
    func stop() {
        pendingSeek = nil
        player.stop()
        player.drawable = nil
        player.media = nil
        state = .idle
        controls = PlaybackControls()
        onChange?()
    }

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        playbackTrace("vlc state=\(player.state.rawValue) playing=\(player.isPlaying) video=\(player.hasVideoOut) bytes=\(player.media?.statistics.readBytes ?? 0)")
        switch player.state {
        case .opening, .buffering: state = .opening
        case .playing: state = .playing
        case .paused: state = .paused
        case .ended: state = .ended
        case .error: state = .failed
        case .stopped: state = .idle
        case .esAdded:
            // Track discovery is a transient event, not a stopped transport.
            if player.isPlaying { state = .playing }
        @unknown default: break
        }
        publishControls()
        onChange?()
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        if player.isPlaying { state = .playing }
        publishControls()
        onChange?()
    }
}
