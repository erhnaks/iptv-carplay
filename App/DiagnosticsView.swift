import SwiftUI

struct DiagnosticsView: View {
    @ObservedObject var playback: PlaybackCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var notices = false

    var body: some View {
        NavigationStack {
            List {
                Section("Playback controls") {
                    Button("Play native HLS sample", systemImage: "play.rectangle") {
                        dismiss()
                        // Let the diagnostic sheet close before presenting the player.
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(400))
                            playback.play(url: DiagnosticSample.url, title: String(localized: "BipBop · Apple HLS sample"), using: .native)
                        }
                    }.accessibilityIdentifier("nativeSample")
                    Button("Play sample with VLC", systemImage: "play.tv") {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(400))
                            playback.play(url: DiagnosticSample.url, title: String(localized: "BipBop · Apple HLS sample"), using: .vlc)
                        }
                    }.accessibilityIdentifier("vlcSample")
                    Text("Both controls use the same public HTTPS HLS sample from Apple.").font(.caption).foregroundStyle(.secondary)
                }
                #if HARBOR_CARPLAY
                Section("Current signals") {
                    LabeledContent("CarPlay connected", value: yesNo(playback.carConnected))
                    LabeledContent("Vehicle video capability", value: yesNo(playback.carSupportsVideo))
                    LabeledContent("Native external playback", value: yesNo(playback.externalPlaybackActive))
                    LabeledContent("VLC local video output", value: yesNo(playback.localVideo))
                    LabeledContent("Audio port types", value: playback.routeSummary.isEmpty ? String(localized: "No active playback") : playback.routeSummary)
                    LabeledContent("Active preparation", value: playback.compatibility.activePreparation.displayName)
                    LabeledContent("Prepared segments", value: "\(playback.compatibility.preparedSegments)")
                    LabeledContent("Playlist requests", value: "\(playback.compatibility.playlistRequests)")
                    LabeledContent("Segment requests", value: "\(playback.compatibility.segmentRequests)")
                    if !playback.compatibility.message.isEmpty { Text(verbatim: playback.compatibility.message) }
                    if !playback.compatibility.addresses.isEmpty {
                        Menu("Delivery address for next stream") {
                            ForEach(playback.compatibility.addresses) { address in
                                Button("\(address.interface) · \(address.host)") {
                                    UserDefaults.standard.set(address.host, forKey: "HarborBridgePreferredHost")
                                }
                            }
                        }
                    }
                }
                StartupTimingSection(snapshot: playback.compatibility.startupSnapshot)
                Section {
                    Text("The native HLS control diagnoses routing on supported hardware. It doesn't establish general IPTV format support. External playback status alone doesn't prove picture and sound.")
                    Text("VLC-to-CarPlay video is unproven. Phone video, an audio route, AirPlay audio, and screen mirroring do not establish receiver video delivery. Confirm picture and sound on supported physical hardware.")
                    Text("Video needs a compatible vehicle and the system's permission while parked. Ordinary CarPlay support, including in a Honda, doesn't establish video support.")
                }
                #endif
                Section {
                    Button("Open-source licenses") { notices = true }
                    #if HARBOR_CARPLAY
                    Link("CarPlay developer information", destination: URL(string: "https://developer.apple.com/carplay/")!)
                    #endif
                }
            }
            .navigationTitle("Playback checks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $notices) { LicensesView() }
        }
    }

    private func yesNo(_ value: Bool) -> String { String(localized: value ? "Yes" : "No") }
}

private struct StartupTimingSection: View {
    let snapshot: PlaybackStartupTiming.Snapshot?

    var body: some View {
        Section("Startup timing") {
            if let snapshot {
                if snapshot.context == .backendPreparation { Text("Backend preparation check") }
                LabeledContent("Timing status", value: statusTitle(snapshot.status))
                LabeledContent("Elapsed startup", value: seconds(snapshot.elapsedMilliseconds))
                if snapshot.pausedMilliseconds > 0 {
                    LabeledContent("Paused time", value: seconds(snapshot.pausedMilliseconds))
                }
                LabeledContent("Attempts", value: String(snapshot.attempts.count))
                if let waiting = snapshot.waitingFor {
                    LabeledContent("Waiting for", value: eventTitle(waiting))
                }
                if let latest = snapshot.attempts.last {
                    LabeledContent("Preparation", value: latest.preparation.displayName)
                    timingRows(latest)
                }
                if snapshot.attempts.count > 1 {
                    DisclosureGroup("Earlier attempts") {
                        ForEach(Array(snapshot.attempts.dropLast())) { attempt in
                            Text(verbatim: attempt.preparation.displayName).font(.headline)
                            LabeledContent("Attempt elapsed", value: seconds(attempt.elapsedMilliseconds))
                            timingRows(attempt)
                        }
                    }
                }
                Text("Timings can overlap and include pauses. Player and network signals do not confirm visible picture or sound.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Play a title to measure startup.")
            }
        }
    }

    @ViewBuilder
    private func timingRows(_ attempt: PlaybackStartupTiming.AttemptSnapshot) -> some View {
        ForEach(PlaybackStartupTiming.Phase.allCases, id: \.rawValue) { phase in
            if let value = attempt.phasesMilliseconds[phase.rawValue] {
                LabeledContent(phaseTitle(phase), value: seconds(value))
            }
        }
    }

    private func seconds(_ milliseconds: Int) -> String {
        String(format: String(localized: "%.2f s"), Double(milliseconds) / 1_000)
    }

    private func statusTitle(_ status: PlaybackStartupTiming.Status) -> String {
        switch status {
        case .recording: String(localized: "Timing in progress")
        case .complete: String(localized: "Playback signals observed")
        case .failed: String(localized: "Playback failed")
        case .stopped: String(localized: "Stopped")
        case .ended: String(localized: "Playback ended")
        }
    }

    private func phaseTitle(_ phase: PlaybackStartupTiming.Phase) -> String {
        switch phase {
        case .previousStreamCleanup: String(localized: "Previous stream cleanup")
        case .inputObservation: String(localized: "Input data observed")
        case .sourceOpening: String(localized: "Source opening / preparation")
        case .keyframeWait: String(localized: "Waiting for keyframe")
        case .firstChunk: String(localized: "Preparing first chunk")
        case .startupBuffer: String(localized: "Filling startup buffer")
        case .playerLoading: String(localized: "Player loading")
        case .externalPlayback: String(localized: "External playback signal")
        case .segmentRequest: String(localized: "Waiting for segment request")
        case .segmentResponse: String(localized: "Sending segment response")
        case .playbackClock: String(localized: "Playback clock advance")
        case .sourceResolution: String(localized: "Source address recovery")
        }
    }

    private func eventTitle(_ event: PlaybackStartupTiming.Event) -> String {
        switch event {
        case .teardownFinished: String(localized: "Previous stream cleanup")
        case .deliveryReady: String(localized: "Local delivery listener")
        case .sourceOpenRequested: String(localized: "Source open request")
        case .inputDataObserved: String(localized: "Input data observed")
        case .firstMuxedBytes: String(localized: "First prepared stream bytes")
        case .videoIdentified: String(localized: "Video track discovery")
        case .firstKeyframe: String(localized: "First independent video frame")
        case .firstSegment: String(localized: "First video chunk")
        case .playlistReady: String(localized: "Startup buffer")
        case .playerOpenRequested: String(localized: "Native player handoff")
        case .playerReady: String(localized: "Player ready")
        case .playerPlaying: String(localized: "Player reports playing")
        case .externalPlaybackActive: String(localized: "External playback signal")
        case .firstPlaylistRequested: String(localized: "First playlist request")
        case .firstSegmentRequested: String(localized: "First segment request")
        case .firstSegmentSent: String(localized: "First segment response")
        case .clockAdvanced: String(localized: "Playback clock advance")
        case .sourceResolutionStarted, .sourceResolutionFinished: String(localized: "Source address recovery")
        }
    }
}

private struct LicensesView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(verbatim: read("ThirdPartyNotices"))
                    Text(verbatim: read("VLCKit-LICENSE"))
                }.font(.caption).textSelection(.enabled).padding()
            }
            .navigationTitle("Open-source licenses")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
    private func read(_ name: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }
}
