import AVKit
import Darwin
import UIKit
import VLCKitSPM

@MainActor
final class CompatibilityPlaybackEngine: NSObject, PlaybackEngine, @preconcurrency VLCMediaPlayerDelegate {
    enum Mode: String { case automatic, repackage, audioOnly, convert }
    private var producerSession: BridgeVLCProducer?
    private var producer: VLCMediaPlayer? { producerSession?.player }
    private let output: NativePlaybackEngine
    var mode: Mode = .automatic
    var preferredNativeURL: URL?
    var startupRequestedAt: TimeInterval?
    private(set) var startupTimings: PlaybackStartupTiming?
    var startupSnapshot: PlaybackStartupTiming.Snapshot? {
        startupTimings?.snapshot(at: ProcessInfo.processInfo.systemUptime)
    }
    #if DEBUG
    private var persistedStartupData: Data?
    #endif
    private(set) var activePreparation: PlaybackPreparation = .repackage
    private var sessionMode: Mode = .automatic
    private var automaticPlan: AutomaticPlaybackPlan?
    private var effectiveSourceURL: URL?
    #if DEBUG
    var deliveryProbeOnly = false
    #endif
    private(set) var state: PlaybackState = .idle
    private(set) var message = ""
    private(set) var preparedSegments = 0
    private(set) var generatedSeconds: Double = 0
    private(set) var playlistRequests = 0
    private(set) var segmentRequests = 0
    private(set) var otherDeviceRequests = 0
    private(set) var sourceReadBytes = 0
    private(set) var packagedBytes = 0
    private(set) var packagedVideoType: UInt8?
    private var packagedStreamTypes: [UInt8] = []
    private var decodedVideoBlocks = 0, decodedAudioBlocks = 0
    private var producerState = "idle"
    private var failureSignals: [String] = []
    private var sourceHTTPStatus = 0
    private var sourceURL: URL?
    private var sourceProbe: Task<Void, Never>?
    private var sourceProbeResult: [String: Int] = [:]
    private var sourceProbeMetadata: [String: String] = [:]
    private var resolvedSourceAttempt = false
    private var nativeFailure: [String: String] = [:]
    private var preparedPlaylist = ""
    private(set) var addresses: [BridgeHTTPServer.Address] = []
    var onChange: (() -> Void)?
    var elapsed: TimeInterval { startedOutput ? output.elapsed : 0 }
    // Conversion is paced with bounded rolling storage; this prototype only seeks
    // within the prepared HLS window, not arbitrary positions in the original VOD.
    var duration: TimeInterval { output.duration }
    var externalPlaybackActive: Bool { startedOutput && output.externalPlaybackActive }
    private var generation = UUID()
    private var startup: Task<Void, Never>?
    private var teardown: Task<Void, Never>?
    private var worker: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var server: BridgeHTTPServer?
    private var directory: URL?
    private var deliveryURL: URL?
    private var candidateURLs: [URL] = []
    private var startedOutput = false
    private var outputProgress = PlaybackStartupProgress()
    private var sourceEnded = false
    private var paused = false
    private var shuttingDown = false
    private var preparationTask: UIBackgroundTaskIdentifier = .invalid

    init(output: NativePlaybackEngine) {
        self.output = output
        super.init()
    }

    func play(_ url: URL) {
        if startupTimings?.finish(.stopped, at: ProcessInfo.processInfo.systemUptime) == true {
            #if DEBUG
            if let snapshot = startupSnapshot, let data = timingData(snapshot) {
                persistStartupHistory(snapshot, data: data)
            }
            #endif
        }
        var context = PlaybackStartupTiming.Context.playback
        #if DEBUG
        if deliveryProbeOnly { context = .backendPreparation }
        #endif
        startupTimings = PlaybackStartupTiming(requestedAt: startupRequestedAt ?? ProcessInfo.processInfo.systemUptime,
                                               context: context)
        startupRequestedAt = nil
        #if DEBUG
        persistedStartupData = nil
        #endif
        var native = preferredNativeURL ?? (url.pathExtension.lowercased() == "m3u8" ? url : nil)
        #if DEBUG
        if deliveryProbeOnly { native = nil }
        #endif
        let plan = mode == .automatic ? AutomaticPlaybackPlan(nativeAvailable: native != nil) : nil
        let preparation = plan?.current ?? PlaybackPreparation(rawValue: mode.rawValue) ?? .repackage
        start(url, original: url, resolved: false, preparation: preparation, plan: plan,
              requestedMode: mode, nativeURL: native)
    }

    private func start(_ url: URL, original: URL, resolved: Bool, preparation: PlaybackPreparation,
                       plan: AutomaticPlaybackPlan?, requestedMode: Mode, nativeURL: URL? = nil,
                       initiallyPaused: Bool = false) {
        resetPlayback()
        startupTimings?.beginAttempt(preparation, at: ProcessInfo.processInfo.systemUptime)
        startupTimings?.setPaused(initiallyPaused, at: ProcessInfo.processInfo.systemUptime)
        sessionMode = requestedMode; automaticPlan = plan; activePreparation = preparation
        effectiveSourceURL = url; paused = initiallyPaused
        sourceURL = original
        resolvedSourceAttempt = resolved
        #if DEBUG
        if !deliveryProbeOnly { DebugBridgeSource.save(original) }
        #endif
        let id = generation
        let selectedPreparation = preparation
        state = .opening; message = String(localized: "Preparing video on iPhone…")
        preparationTask = UIApplication.shared.beginBackgroundTask(withName: "Prepare CarPlay video") { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == id, self.preparationTask != .invalid else { return }
                self.fail(String(localized: "Video preparation was interrupted. Open Harbor on iPhone and try again."))
            }
        }
        changed()
        let previousTeardown = teardown
        startup = Task { [weak self] in
            guard let self else { return }
            do {
                await previousTeardown?.value
                try Task.checkCancellation()
                guard generation == id else { return }
                markTiming(.teardownFinished)
                if selectedPreparation == .native, let nativeURL {
                    startedOutput = true
                    message = String(localized: "Opening native stream…")
                    output.controller.requiresLinearPlayback = false
                    markTiming(.playerOpenRequested)
                    output.play(nativeURL)
                    if paused { output.pause() }
                    watchOutput(generation: id, timeout: 15)
                    changed()
                    return
                }
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Harbor-HLS-" + UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                guard generation == id else { try? FileManager.default.removeItem(at: folder); return }
                directory = folder
                let fifo = folder.appendingPathComponent("input.ts")
                guard mkfifo(fifo.path, 0o600) == 0 else { throw BridgeWorker.Failure.pipe }
                addresses = BridgeHTTPServer.addresses()
                guard !addresses.isEmpty else { throw BridgeHTTPServer.Failure.noLocalNetwork }
                let token = UUID().uuidString.replacingOccurrences(of: "-", with: "") + UUID().uuidString.replacingOccurrences(of: "-", with: "")
                let server = BridgeHTTPServer(directory: folder, token: token, addresses: addresses)
                self.server = server
                server.onRequest = { [weak self] playlist, otherDevice in
                    Task { @MainActor in
                        guard let self, self.generation == id else { return }
                        if playlist { self.playlistRequests += 1 } else { self.segmentRequests += 1 }
                        if otherDevice { self.otherDeviceRequests += 1 }
                        self.changed()
                    }
                }
                server.onTimingEvent = { [weak self] event, at in
                    Task { @MainActor in
                        guard let self, self.generation == id else { return }
                        switch event {
                        case .playlistRequested: self.markTiming(.firstPlaylistRequested, at: at)
                        case .segmentRequested: self.markTiming(.firstSegmentRequested, at: at)
                        case .segmentResponseSent: self.markTiming(.firstSegmentSent, at: at)
                        }
                        self.changed()
                    }
                }
                let port = try await server.start()
                guard generation == id, !Task.isCancelled else { return }
                markTiming(.deliveryReady)
                candidateURLs = addresses.compactMap { URL(string: "http://\($0.host):\(port)/\(token)/index.m3u8") }
                let preferred = UserDefaults.standard.string(forKey: "HarborBridgePreferredHost")
                deliveryURL = candidateURLs.first { $0.host == preferred } ?? candidateURLs.first
                let owner = self
                let clock: @Sendable () async -> BridgeWorker.Clock = {
                    await MainActor.run {
                        guard owner.generation == id else { return .init(position: 0, ended: true, paused: false) }
                        return .init(position: owner.elapsed, ended: owner.sourceEnded, paused: owner.paused)
                    }
                }
                worker = Task.detached(priority: .userInitiated) {
                    do {
                        try await BridgeWorker.run(fifo: fifo, directory: folder, remuxOnly: selectedPreparation != .convert,
                                                   clock: clock) { progress in
                            await owner.received(progress, generation: id)
                        }
                    } catch is CancellationError {
                    } catch {
                        await owner.workerFailed(error, generation: id)
                    }
                }
                let media = VLCMedia(url: url)
                media.addOption(":sout=#" + selectedPreparation.streamOutput(destination: fifo.path))
                media.addOption(":sout-ts-use-key-frames")
                media.addOption(":sout-ts-shaping=200")
                media.addOption(":network-caching=1000")
                media.addOption(":no-sout-all")
                guard let session = BridgeVLCProducer(library: VLCLibrary.shared()) else { throw BridgeWorker.Failure.pipe }
                producerSession = session
                session.player.delegate = self
                session.player.drawable = nil
                session.player.media = media
                markTiming(.sourceOpenRequested)
                session.player.play()
                if paused { session.player.pause() }
                playbackTrace("compatibility producer started preparation=\(selectedPreparation.rawValue)")
                changed()
                deadline = Task { [weak self] in
                    var activeSeconds = 0
                    while !Task.isCancelled, activeSeconds < 45 {
                        try? await Task.sleep(for: .seconds(1))
                        guard let self, self.generation == id, !self.startedOutput else { return }
                        self.sampleProducer()
                        if self.inspectInputCodecs() { return }
                        self.changed()
                        if !self.paused { activeSeconds += 1 }
                    }
                    guard !Task.isCancelled, let self, self.generation == id, !self.startedOutput else { return }
                    if self.packagedBytes > 0, self.fallback(incompatibleVideo: true) { return }
                    if self.sourceReadBytes == 0, self.packagedBytes == 0 {
                        self.fail(String(localized: "No stream data arrived. Check that this title plays on iPhone, then try again."))
                    } else {
                        self.fail(String(localized: "Video preparation timed out. Try another playback mode or stream."))
                    }
                }
            } catch is CancellationError {
            } catch {
                guard generation == id else { return }
                if error is BridgeHTTPServer.Failure {
                    fail(String(localized: "Connect iPhone and receiver to a reachable local network, then try again."))
                } else { fail(String(localized: "Unable to prepare video on iPhone. Try another playback mode.")) }
            }
        }
    }

    func resume() {
        startupTimings?.setPaused(false, at: ProcessInfo.processInfo.systemUptime)
        paused = false
        if !sourceEnded { producer?.play() }
        if startedOutput { output.resume() } else { state = .opening; changed() }
    }
    func pause() {
        startupTimings?.setPaused(true, at: ProcessInfo.processInfo.systemUptime)
        paused = true
        producer?.pause()
        if startedOutput { output.pause() }
        state = .paused; changed()
    }
    func stop() {
        startupTimings?.finish(.stopped, at: ProcessInfo.processInfo.systemUptime)
        resetPlayback()
    }

    private func resetPlayback() {
        generation = UUID()
        releaseResources()
        state = .idle; message = ""; preparedSegments = 0; generatedSeconds = 0
        playlistRequests = 0; segmentRequests = 0; otherDeviceRequests = 0
        sourceReadBytes = 0; packagedBytes = 0; packagedVideoType = nil; producerState = "idle"
        failureSignals = []; sourceHTTPStatus = 0
        sourceProbeResult = [:]; nativeFailure = [:]; preparedPlaylist = ""; sourceURL = nil
        sourceProbeMetadata = [:]
        resolvedSourceAttempt = false
        packagedStreamTypes = []; decodedVideoBlocks = 0; decodedAudioBlocks = 0
        automaticPlan = nil; effectiveSourceURL = nil
        changed()
    }

    func outputChanged() {
        guard startedOutput, !shuttingDown else { return }
        if output.itemReadyForPlayback { markTiming(.playerReady) }
        if output.externalPlaybackActive { markTiming(.externalPlaybackActive) }
        if output.state == .failed {
            nativeFailure = output.failureDetails
            if fallback() { return }
            fail(String(localized: "Video was prepared, but native playback failed. Check receiver connectivity or try Convert to H.264."))
        } else {
            state = output.state
            if state == .playing {
                markTiming(.playerPlaying)
                startupTimings?.observePlaybackPosition(output.elapsed, at: ProcessInfo.processInfo.systemUptime)
                if !paused {
                    outputProgress.observe(isPlaying: true, itemReady: output.itemReadyForPlayback, position: output.elapsed)
                }
                if outputProgress.hasAdvanced {
                    automaticPlan?.markPlaying()
                    endPreparationTask()
                    switch activePreparation {
                    case .native: message = String(localized: "Playing directly with native playback")
                    case .audioOnly: message = String(localized: "Audio converted to AAC. Original video preserved.")
                    case .repackage: message = String(localized: "Playing original video and audio")
                    case .convert: message = String(localized: "Playing video prepared on iPhone")
                    }
                }
            }
            if !outputProgress.hasAdvanced, !paused,
               state == .playing || state == .paused {
                state = .opening
            }
            if state == .ended { startupTimings?.finish(.ended, at: ProcessInfo.processInfo.systemUptime) }
            changed()
        }
    }

    func mediaPlayerStateChanged(_ notification: Notification) {
        guard !shuttingDown, directory != nil,
              let sender = notification.object as? VLCMediaPlayer, sender === producer else { return }
        sampleProducer()
        if sender.state == .error {
            let failedSource = sourceURL
            if !startedOutput, packagedBytes == 0, !resolvedSourceAttempt,
               failureSignals.contains("source.dns_failed"), let failedSource,
               ["http", "https"].contains(failedSource.scheme?.lowercased() ?? "") {
                recoverSource(failedSource)
                return
            }
            let networkFailure = sourceHTTPStatus >= 400 || failureSignals.contains {
                $0.hasPrefix("source.")
            }
            if !networkFailure {
                if inspectInputCodecs() { return }
                if fallback() { return }
            }
            if sourceHTTPStatus > 0 {
                fail(String(format: String(localized: "Source returned HTTP %d. Try this title on iPhone."), Int32(sourceHTTPStatus)))
            } else {
                fail(String(localized: "Stream preparation failed. Try this title on iPhone or another playback mode."))
            }
            #if DEBUG
            if let failedSource { probeSource(failedSource) }
            #endif
        }
        else if sender.state == .ended { sourceEnded = true; changed() }
    }

    private func received(_ progress: BridgeWorker.Progress, generation id: UUID) {
        guard generation == id, directory != nil else { return }
        preparedSegments = progress.segments; generatedSeconds = progress.duration
        packagedBytes = progress.bytes
        packagedVideoType = progress.videoType
        packagedStreamTypes = progress.streamTypes
        let observations = progress.observations
        if let at = observations.firstBytesAt { markTiming(.firstMuxedBytes, at: at) }
        if let at = observations.videoIdentifiedAt { markTiming(.videoIdentified, at: at) }
        if let at = observations.firstKeyframeAt { markTiming(.firstKeyframe, at: at) }
        if let at = observations.firstSegmentAt { markTiming(.firstSegment, at: at) }
        if progress.segments >= 3 || progress.ended && progress.segments > 0 { markTiming(.playlistReady) }
        sampleProducer()
        if let profile = StreamCodecProfile.transport(video: progress.videoType, streams: progress.streamTypes),
           let next = automaticPlan?.inspect(profile) {
            restartAutomatically(next)
            return
        }
        if activePreparation == .audioOnly, let type = progress.videoType, type != 0x1b {
            fail(String(localized: "This video needs conversion. Choose Convert to H.264, then select it again."))
            return
        }
        #if DEBUG
        if deliveryProbeOnly {
            if progress.segments >= 3 || progress.ended && progress.segments > 0 {
                deadline?.cancel(); deadline = nil
                message = "Delivery probe ready"
            }
            changed()
            return
        }
        #endif
        if !startedOutput, progress.segments >= 3 || progress.ended && progress.segments > 0, let deliveryURL {
            startedOutput = true
            deadline?.cancel(); deadline = nil
            message = String(localized: "Video prepared. Connecting to receiver…")
            output.controller.requiresLinearPlayback = true
            markTiming(.playerOpenRequested)
            output.play(deliveryURL)
            if paused { output.pause() }
            playbackTrace("compatibility HLS ready segments=\(progress.segments)")
            watchOutput(generation: id, timeout: 45)
        }
        changed()
    }

    private func workerFailed(_ error: Error, generation id: UUID) {
        guard generation == id else { return }
        if case BridgeWorker.Failure.stalled = error {
            fail(String(localized: "The source stopped supplying stream data. Try again."))
            return
        }
        if fallback(incompatibleVideo: true) { return }
        if case BridgeWorker.Failure.incompatibleVideo = error {
            fail(String(localized: "This video needs conversion. Choose Convert to H.264, then select it again."))
        } else { fail(String(localized: "Unable to package this stream. Try Convert to H.264 or another stream.")) }
    }

    @discardableResult
    private func fallback(incompatibleVideo: Bool = false) -> Bool {
        guard let next = automaticPlan?.failed(incompatibleVideo: incompatibleVideo) else { return false }
        restartAutomatically(next)
        return true
    }

    private func restartAutomatically(_ next: PlaybackPreparation) {
        guard let original = sourceURL, let effective = effectiveSourceURL else { return }
        let plan = automaticPlan, resolved = resolvedSourceAttempt, selectedMode = sessionMode, wasPaused = paused
        playbackTrace("automatic preparation changed to=\(next.rawValue)")
        start(effective, original: original, resolved: resolved, preparation: next, plan: plan,
              requestedMode: selectedMode, initiallyPaused: wasPaused)
    }

    @discardableResult
    private func inspectInputCodecs() -> Bool {
        guard automaticPlan != nil, !startedOutput, let producer else { return false }
        let tracks = (producer.media?.tracksInformation as? [[String: Any]]) ?? []
        let videos = tracks.filter { ($0[VLCMediaTracksInformationType] as? String) == VLCMediaTracksInformationTypeVideo }
        guard let video = videos.first?[VLCMediaTracksInformationCodec] as? NSNumber else { return false }
        let audioTracks = tracks.filter { ($0[VLCMediaTracksInformationType] as? String) == VLCMediaTracksInformationTypeAudio }
        let selected = audioTracks.first {
            ($0[VLCMediaTracksInformationId] as? NSNumber)?.int32Value == producer.currentAudioTrackIndex
        } ?? audioTracks.first
        let audio = (selected?[VLCMediaTracksInformationCodec] as? NSNumber).map { [StreamCodecProfile.fourCC($0.uint32Value)] } ?? []
        let profile = StreamCodecProfile(video: StreamCodecProfile.fourCC(video.uint32Value), audio: audio)
        guard let next = automaticPlan?.inspect(profile) else { return false }
        restartAutomatically(next)
        return true
    }

    private func watchOutput(generation id: UUID, timeout: Int) {
        deadline?.cancel()
        deadline = Task { [weak self] in
            var waiting = 0
            while !Task.isCancelled, waiting < timeout {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.generation == id else { return }
                if self.paused { continue }
                switch self.output.state {
                case .playing where self.outputProgress.hasAdvanced: waiting = 0
                case .playing, .opening: waiting += 1
                case .paused where !self.outputProgress.hasAdvanced: waiting += 1
                default: return
                }
            }
            guard !Task.isCancelled, let self, self.generation == id else { return }
            if self.fallback() { return }
            self.fail(String(localized: "Video was prepared, but the receiver is not loading it. Check the delivery address and local network."))
        }
    }

    private func fail(_ reason: String) {
        sampleProducer()
        startupTimings?.finish(.failed, at: ProcessInfo.processInfo.systemUptime)
        #if DEBUG
        if let directory {
            preparedPlaylist = (try? String(contentsOf: directory.appendingPathComponent("index.m3u8"), encoding: .utf8)) ?? ""
        }
        #endif
        generation = UUID()
        releaseResources()
        state = .failed; message = reason
        playbackTrace("compatibility failed mode=\(mode.rawValue) preparedSegments=\(preparedSegments)")
        changed()
    }

    private func releaseResources() {
        endPreparationTask()
        shuttingDown = true; startedOutput = false; paused = false; sourceEnded = false
        outputProgress = PlaybackStartupProgress()
        startup?.cancel(); startup = nil; deadline?.cancel(); deadline = nil
        sourceProbe?.cancel(); sourceProbe = nil
        let oldWorker = worker; worker = nil; oldWorker?.cancel()
        // VLCKit's stop() returns before its writer closes. Retire this player
        // with synchronous libVLC stop off MainActor, keeping a separate reader
        // alive until the native input and output threads have actually joined.
        let drain = directory.map { BridgePipeDrain(fifo: $0.appendingPathComponent("input.ts")) }
        drain?.start()
        let retired = producerSession; producerSession = nil
        retired?.player.delegate = nil
        server?.stop(); server = nil
        output.stop(); output.controller.requiresLinearPlayback = false
        let oldDirectory = directory; directory = nil; deliveryURL = nil; candidateURLs = []
        let previousTeardown = teardown
        teardown = Task {
            await previousTeardown?.value
            if let retired {
                await withCheckedContinuation { continuation in
                    retired.stop { continuation.resume() }
                }
            }
            await oldWorker?.value
            drain?.finish()
            if let oldDirectory { try? FileManager.default.removeItem(at: oldDirectory) }
        }
        shuttingDown = false
    }

    private func endPreparationTask() {
        if preparationTask != .invalid {
            UIApplication.shared.endBackgroundTask(preparationTask)
            preparationTask = .invalid
        }
    }

    private func changed() {
        #if DEBUG
        // A private, app-container-only report lets development check network delivery
        // without capturing the protected simulator window. No source URL or title.
        var report: [String: Any] = ["state": state.text, "mode": sessionMode.rawValue, "message": message,
            "activePreparation": activePreparation.rawValue, "automaticAttempts": automaticPlan?.attempts.map(\.rawValue) ?? [],
            "preparedSegments": preparedSegments, "generatedSeconds": generatedSeconds,
            "playlistRequests": playlistRequests, "segmentRequests": segmentRequests,
            "otherDeviceRequests": otherDeviceRequests, "externalPlayback": externalPlaybackActive,
            "sourceReadBytes": sourceReadBytes, "packagedBytes": packagedBytes,
            "packagedVideoType": packagedVideoType.map(Int.init) ?? -1, "producerState": producerState,
            "packagedStreamTypes": packagedStreamTypes.map(Int.init),
            "decodedVideoBlocks": decodedVideoBlocks, "decodedAudioBlocks": decodedAudioBlocks,
            "failureSignals": failureSignals, "sourceHTTPStatus": sourceHTTPStatus,
            "sourceProbe": sourceProbeResult, "nativeFailure": nativeFailure, "preparedPlaylist": preparedPlaylist,
            "sourceProbeMetadata": sourceProbeMetadata,
            "resolvedSourceAttempt": resolvedSourceAttempt,
            "deliveryURLs": candidateURLs.map(\.absoluteString)]
        if let snapshot = startupSnapshot, let data = timingData(snapshot) {
            report["startupTiming"] = try? JSONSerialization.jsonObject(with: data)
            persistStartupHistory(snapshot, data: data)
        }
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]),
           let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? data.write(to: documents.appendingPathComponent("CarPlayCompatibility.json"), options: .atomic)
        }
        #endif
        onChange?()
    }

    private func sampleProducer() {
        sourceReadBytes = max(sourceReadBytes, Int(producer?.media?.statistics.readBytes ?? 0))
        if sourceReadBytes > 0 { markTiming(.inputDataObserved) }
        decodedVideoBlocks = max(decodedVideoBlocks, Int(producer?.media?.statistics.decodedVideo ?? 0))
        decodedAudioBlocks = max(decodedAudioBlocks, Int(producer?.media?.statistics.decodedAudio ?? 0))
        if let producer { producerState = String(describing: producer.state) }
        if let session = producerSession {
            failureSignals = session.failureSignals
            sourceHTTPStatus = session.sourceHTTPStatus
        }
    }

    private func recoverSource(_ original: URL) {
        markTiming(.sourceResolutionStarted)
        // A single recovery, only before playable output exists. Complete the
        // failed player's teardown before opening either probe or replacement.
        let selectedMode = sessionMode
        let selectedPreparation = activePreparation
        let plan = automaticPlan
        let wasPaused = paused
        generation = UUID()
        releaseResources()
        let id = generation
        state = .opening; message = String(localized: "Resolving stream address on iPhone…")
        preparationTask = UIApplication.shared.beginBackgroundTask(withName: "Resolve CarPlay source") { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == id, self.preparationTask != .invalid else { return }
                self.fail(String(localized: "Video preparation was interrupted. Open Harbor on iPhone and try again."))
            }
        }
        changed()
        let prior = teardown
        sourceProbe = Task { [weak self] in
            await prior?.value
            guard !Task.isCancelled, let self, self.generation == id else { return }
            do {
                let result = try await BridgeSourceResolver.resolve(original)
                guard !Task.isCancelled, self.generation == id else { return }
                self.markTiming(.sourceResolutionFinished)
                self.sourceProbe = nil
                self.start(result.url, original: original, resolved: true,
                           preparation: selectedPreparation, plan: plan, requestedMode: selectedMode,
                           initiallyPaused: wasPaused)
            } catch {
                guard !Task.isCancelled, self.generation == id else { return }
                if case BridgeSourceResolver.Failure.httpStatus(let status) = error {
                    self.sourceHTTPStatus = status
                    self.fail(String(format: String(localized: "Source returned HTTP %d. Try this title on iPhone."), Int32(status)))
                } else {
                    self.fail(String(localized: "The stream address could not be resolved. Check your connection or try another title."))
                }
            }
        }
    }

    #if DEBUG
    private func timingData(_ snapshot: PlaybackStartupTiming.Snapshot) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(snapshot)
    }

    private func persistStartupHistory(_ snapshot: PlaybackStartupTiming.Snapshot, data: Data) {
        guard snapshot.status != .recording, data != persistedStartupData,
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let file = documents.appendingPathComponent("CarPlayStartupTimings.json")
        var history = (try? JSONDecoder().decode([PlaybackStartupTiming.Snapshot].self, from: Data(contentsOf: file))) ?? []
        history.removeAll { $0.id == snapshot.id }
        history.append(snapshot)
        if let saved = try? JSONEncoder().encode(Array(history.suffix(20))) {
            try? saved.write(to: file, options: .atomic)
            persistedStartupData = data
        }
    }

    private func probeSource(_ url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        let id = generation
        sourceProbe = Task { [weak self] in
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil; config.urlCredentialStorage = nil; config.urlCache = nil
            config.timeoutIntervalForRequest = 8; config.timeoutIntervalForResource = 10
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }
            var request = URLRequest(url: url)
            // Compare the actual GET path. Some IPTV servers reject HEAD even
            // though normal playback works. Stop after headers on success;
            // sample at most 1 KiB of an error response, then cancel the task.
            request.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
            var result: [String: Int] = [:]
            var metadata = ["sourceHost": url.host ?? "", "sourceExtension": url.pathExtension]
            do {
                let (bytes, response) = try await session.bytes(for: request)
                result["httpStatus"] = (response as? HTTPURLResponse)?.statusCode ?? 0
                metadata["responseHost"] = response.url?.host ?? ""
                if result["httpStatus", default: 0] >= 400 {
                    var sample = Data()
                    for try await byte in bytes {
                        sample.append(byte)
                        if sample.count >= 1024 { break }
                    }
                    let text = String(decoding: sample, as: UTF8.self).lowercased()
                    for term in ["dns", "upstream", "bad gateway", "blocked", "not found", "resolve"] {
                        if text.contains(term) { result["errorHint." + term.replacingOccurrences(of: " ", with: "_")] = 1 }
                    }
                }
            } catch {
                let error = error as NSError
                result["urlError"] = error.domain == NSURLErrorDomain ? error.code : 0
            }
            guard !Task.isCancelled, let self, self.generation == id else { return }
            self.sourceProbeResult = result
            self.sourceProbeMetadata = metadata
            self.changed()
        }
    }
    #endif

    private func markTiming(_ event: PlaybackStartupTiming.Event, at time: TimeInterval? = nil) {
        startupTimings?.mark(event, at: time ?? ProcessInfo.processInfo.systemUptime)
    }
}

#if DEBUG
/// Exact-source backend reproduction without persisting credentials in reports.
enum DebugBridgeSource {
    private static let store = ConnectionStore(service: "com.erhan.harboriptv.debug-bridge-source")
    static func save(_ url: URL) { try? store.save(PlaylistConnection(url: url)) }
    static func load() -> URL? { (try? store.load())?.url }
    static func clear() { try? store.remove() }
}
#endif

private final class BridgePipeDrain: @unchecked Sendable {
    private let fd: Int32
    private let lock = NSLock()
    private var finished = false
    init(fifo: URL) {
        // Open before cancelling the last reader can leave a blocked VLC write.
        fd = open(fifo.path, O_RDONLY | O_NONBLOCK)
    }
    func finish() { lock.lock(); finished = true; lock.unlock() }
    private var isFinished: Bool { lock.lock(); defer { lock.unlock() }; return finished }
    func start() {
        DispatchQueue(label: "Harbor.HLSStopDrain").async { [self] in
            guard fd >= 0 else { return }
            defer { close(fd) }
            var bytes = [UInt8](repeating: 0, count: 64 * 1024)
            while !isFinished {
                if read(fd, &bytes, bytes.count) <= 0 { usleep(1_000) }
            }
        }
    }
}

