import Foundation

/// Monotonic, source-free startup observations. Events describe app/network
/// signals; none establishes that a receiver visibly rendered a video frame.
struct PlaybackStartupTiming: Sendable {
    enum Event: String, CaseIterable, Codable, Sendable {
        case teardownFinished, deliveryReady, sourceOpenRequested, inputDataObserved
        case firstMuxedBytes, videoIdentified, firstKeyframe, firstSegment, playlistReady
        case playerOpenRequested, playerReady, playerPlaying, externalPlaybackActive
        case firstPlaylistRequested, firstSegmentRequested, firstSegmentSent, clockAdvanced
        case sourceResolutionStarted, sourceResolutionFinished
    }

    enum Phase: String, CaseIterable, Sendable {
        case previousStreamCleanup, inputObservation, sourceOpening, keyframeWait, firstChunk, startupBuffer
        case playerLoading, externalPlayback, segmentRequest, segmentResponse, playbackClock, sourceResolution

        var bounds: (Event?, Event) {
            switch self {
            case .previousStreamCleanup: (nil, .teardownFinished)
            case .inputObservation: (.sourceOpenRequested, .inputDataObserved)
            case .sourceOpening: (.sourceOpenRequested, .firstMuxedBytes)
            case .keyframeWait: (.firstMuxedBytes, .firstKeyframe)
            case .firstChunk: (.firstKeyframe, .firstSegment)
            case .startupBuffer: (.firstSegment, .playlistReady)
            case .playerLoading: (.playerOpenRequested, .playerReady)
            case .externalPlayback: (.playerOpenRequested, .externalPlaybackActive)
            case .segmentRequest: (.playerOpenRequested, .firstSegmentRequested)
            case .segmentResponse: (.firstSegmentRequested, .firstSegmentSent)
            case .playbackClock: (.playerOpenRequested, .clockAdvanced)
            case .sourceResolution: (.sourceResolutionStarted, .sourceResolutionFinished)
            }
        }
    }

    enum Status: String, Codable, Sendable { case recording, complete, failed, stopped, ended }
    enum Context: String, Codable, Sendable { case playback, backendPreparation }

    struct AttemptSnapshot: Codable, Identifiable, Sendable {
        let id: Int
        let preparation: PlaybackPreparation
        let offsetMilliseconds: Int
        let elapsedMilliseconds: Int
        let pausedMilliseconds: Int
        let milestonesMilliseconds: [String: Int]
        let phasesMilliseconds: [String: Int]
        let outcome: String
    }

    struct Snapshot: Codable, Sendable {
        let schemaVersion: Int
        let id: UUID
        let context: Context
        let status: Status
        let elapsedMilliseconds: Int
        let pausedMilliseconds: Int
        let waitingFor: Event?
        let attempts: [AttemptSnapshot]
    }

    private struct Attempt: Sendable {
        let preparation: PlaybackPreparation
        let startedAt: TimeInterval
        var endedAt: TimeInterval?
        var milestones: [Event: TimeInterval] = [:]
        var initialPosition: TimeInterval?
        var pauseStartedAt: TimeInterval?
        var pausedSeconds: TimeInterval = 0
        var outcome = "recording"
    }

    let id: UUID
    private let context: Context
    private let requestedAt: TimeInterval
    private var attempts: [Attempt] = []
    private var finishedAt: TimeInterval?
    private(set) var status: Status = .recording

    init(requestedAt: TimeInterval, id: UUID = UUID(), context: Context = .playback) {
        self.requestedAt = requestedAt.isFinite ? requestedAt : 0
        self.id = id
        self.context = context
    }

    mutating func beginAttempt(_ preparation: PlaybackPreparation, at time: TimeInterval) {
        guard status == .recording, time.isFinite, time >= requestedAt, attempts.count < 16 else { return }
        if !attempts.isEmpty {
            let index = attempts.count - 1
            guard time >= attempts[index].startedAt else { return }
            closePause(at: time, index: index)
            attempts[index].endedAt = time
            attempts[index].outcome = "replaced"
        }
        attempts.append(.init(preparation: preparation, startedAt: time))
    }

    @discardableResult
    mutating func mark(_ event: Event, at time: TimeInterval) -> Bool {
        guard let index = attempts.indices.last, time.isFinite, time >= attempts[index].startedAt,
              finishedAt.map({ time <= $0 }) ?? true else { return false }
        if let previous = attempts[index].milestones[event], previous <= time { return false }
        attempts[index].milestones[event] = time
        let observed = attempts[index].milestones
        if status == .recording, observed[.playerPlaying] != nil, let advanced = observed[.clockAdvanced],
           attempts[index].preparation == .native || observed[.firstSegmentSent] != nil {
            finish(.complete, at: max(advanced, observed[.firstSegmentSent] ?? advanced, observed[.playerPlaying] ?? advanced))
        }
        return true
    }

    mutating func observePlaybackPosition(_ position: TimeInterval, at time: TimeInterval) {
        guard status == .recording, let index = attempts.indices.last, position.isFinite,
              time.isFinite, time >= attempts[index].startedAt,
              attempts[index].milestones[.playerPlaying] != nil,
              attempts[index].pauseStartedAt == nil else { return }
        if let initial = attempts[index].initialPosition {
            if position > initial + 0.05 { mark(.clockAdvanced, at: time) }
        } else {
            attempts[index].initialPosition = position
        }
    }

    mutating func setPaused(_ paused: Bool, at time: TimeInterval) {
        guard status == .recording, let index = attempts.indices.last,
              time.isFinite, time >= attempts[index].startedAt else { return }
        if paused {
            if attempts[index].pauseStartedAt == nil { attempts[index].pauseStartedAt = time }
        } else { closePause(at: time, index: index) }
    }

    @discardableResult
    mutating func finish(_ result: Status, at time: TimeInterval) -> Bool {
        guard status == .recording, result != .recording, time.isFinite, time >= requestedAt else { return false }
        if let index = attempts.indices.last {
            guard time >= attempts[index].startedAt else { return false }
            closePause(at: time, index: index)
            attempts[index].endedAt = time
            attempts[index].outcome = result.rawValue
        }
        status = result; finishedAt = time
        return true
    }

    func snapshot(at now: TimeInterval) -> Snapshot {
        let end = finishedAt ?? (now.isFinite ? max(now, requestedAt) : requestedAt)
        let snapshots = attempts.enumerated().map { index, attempt in
            let attemptEnd = attempt.endedAt ?? end
            let observed = attempt.milestones.filter { $0.value <= attemptEnd }
            let events = Dictionary(uniqueKeysWithValues: observed.map {
                ($0.key.rawValue, Self.milliseconds($0.value - attempt.startedAt))
            })
            var phases: [String: Int] = [:]
            for phase in Phase.allCases {
                let (from, to) = phase.bounds
                let start: TimeInterval?
                if let from { start = observed[from] } else { start = attempt.startedAt }
                guard let finish = observed[to], let start else { continue }
                if finish >= start { phases[phase.rawValue] = Self.milliseconds(finish - start) }
            }
            let ongoingPause = attempt.pauseStartedAt.map { max(0, (attempt.endedAt ?? end) - $0) } ?? 0
            return AttemptSnapshot(id: index + 1, preparation: attempt.preparation,
                offsetMilliseconds: Self.milliseconds(attempt.startedAt - requestedAt),
                elapsedMilliseconds: Self.milliseconds((attempt.endedAt ?? end) - attempt.startedAt),
                pausedMilliseconds: Self.milliseconds(attempt.pausedSeconds + ongoingPause),
                milestonesMilliseconds: events, phasesMilliseconds: phases, outcome: attempt.outcome)
        }
        return Snapshot(schemaVersion: 1, id: id, context: context, status: status,
            elapsedMilliseconds: Self.milliseconds(end - requestedAt),
            pausedMilliseconds: snapshots.reduce(0) { $0 + $1.pausedMilliseconds },
            waitingFor: waitingFor, attempts: snapshots)
    }

    private mutating func closePause(at time: TimeInterval, index: Int) {
        if let start = attempts[index].pauseStartedAt, time >= start {
            attempts[index].pausedSeconds += time - start
            attempts[index].pauseStartedAt = nil
        }
    }

    private var waitingFor: Event? {
        guard status == .recording, let attempt = attempts.last else { return nil }
        let events = attempt.milestones
        if events[.sourceResolutionStarted] != nil, events[.sourceResolutionFinished] == nil { return .sourceResolutionFinished }
        let ordered: [Event] = attempt.preparation == .native
            ? [.teardownFinished, .playerOpenRequested, .playerReady, .playerPlaying, .clockAdvanced]
            : [.teardownFinished, .sourceOpenRequested, .firstMuxedBytes, .firstKeyframe, .firstSegment,
               .playlistReady, .playerOpenRequested, .firstPlaylistRequested, .firstSegmentRequested,
               .firstSegmentSent, .playerPlaying, .clockAdvanced]
        return ordered.first { events[$0] == nil }
    }

    private static func milliseconds(_ seconds: TimeInterval) -> Int {
        guard seconds.isFinite else { return 0 }
        return Int((min(max(0, seconds), 86_400) * 1_000).rounded())
    }
}
