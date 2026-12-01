import SwiftUI

struct PlayerView: View {
    @ObservedObject var playback: PlaybackCoordinator
    @ObservedObject private var engine: VLCPlaybackEngine
    @State private var controlsVisible = true
    @State private var interaction = UUID()
    @State private var trackSelector: TrackSelector?
    @State private var scrubPosition: Double?

    private enum TrackSelector: String, Identifiable {
        case audio, subtitles
        var id: String { rawValue }
    }

    init(playback: PlaybackCoordinator) {
        self.playback = playback
        engine = playback.vlc
    }

    private var displayedPosition: TimeInterval {
        scrubPosition ?? (playback.state == .paused ? engine.controls.seekTarget : nil) ?? engine.controls.elapsed
    }

    private var showsPause: Bool { playback.state == .playing || playback.state == .opening }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCVideoSurface(engine: engine).ignoresSafeArea().allowsHitTesting(false)
            Color.clear.contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) { controlsVisible.toggle() }
                    interaction = UUID()
                }
                .accessibilityLabel("Show playback controls")
                .accessibilityAddTraits(.isButton)
            if controlsVisible {
                LinearGradient(colors: [.black.opacity(0.8), .clear, .black.opacity(0.8)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea().allowsHitTesting(false)
                VStack(spacing: 16) {
                    header
                    Spacer(minLength: 0)
                    transport
                    Spacer(minLength: 0)
                    timeline
                }
                .padding()
                .transition(.opacity)
            }
            if playback.state == .opening {
                ProgressView().tint(.white).offset(y: 64).allowsHitTesting(false)
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .background(.black)
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
        .preferredColorScheme(.dark)
        .onChange(of: playback.state) { _, state in
            if state != .playing { controlsVisible = true }
            interaction = UUID()
        }
        .task(id: interaction) {
            guard playback.state == .playing, controlsVisible, trackSelector == nil,
                  scrubPosition == nil, !UIAccessibility.isVoiceOverRunning else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            withAnimation { controlsVisible = false }
        }
        .sheet(item: $trackSelector, onDismiss: { interaction = UUID() }) { selector in
            NavigationStack {
                List {
                    if selector == .subtitles {
                        trackButton(String(localized: "Off"), id: -1, selector: selector)
                    }
                    ForEach(selector == .audio ? engine.controls.audio : engine.controls.subtitles) { track in
                        trackButton(track.name, id: track.id, selector: selector)
                    }
                }
                .navigationTitle(selector == .audio ? String(localized: "Audio") : String(localized: "Subtitles"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { trackSelector = nil }
                    }
                }
            }
            .tint(.accentColor)
            .preferredColorScheme(.dark)
            .presentationDetents([.medium, .large])
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            Text(verbatim: playback.title).font(.headline).lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            transportButton("Close player", symbol: "xmark") { playback.stop() }
                .font(.title2)
                .accessibilityIdentifier("closePlayer")
        }
    }

    private var transport: some View {
        HStack(spacing: 32) {
            transportButton("Back 10 seconds", symbol: "gobackward.10") {
                engine.skip(by: -10); interaction = UUID()
            }.disabled(!engine.controls.canSeek)
            transportButton(showsPause ? "Pause" : "Play", symbol: showsPause ? "pause.fill" : "play.fill") {
                playback.toggle(); interaction = UUID()
            }.font(.largeTitle)
            transportButton("Forward 10 seconds", symbol: "goforward.10") {
                engine.skip(by: 10); interaction = UUID()
            }.disabled(!engine.controls.canSeek)
        }
        .font(.title).labelStyle(.iconOnly).buttonStyle(.plain)
        .frame(minHeight: 60)
    }

    private func transportButton(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(title))
    }

    private var timeline: some View {
        VStack(spacing: 8) {
            if playback.state == .failed {
                Text(verbatim: playback.failureMessage).font(.footnote)
            }
            HStack {
                Text(verbatim: playback.state.text).font(.caption)
                    .accessibilityIdentifier("playbackState")
                Spacer()
                Button("Audio", systemImage: "waveform") { openTracks(.audio) }
                    .disabled(engine.controls.audio.isEmpty)
                    .accessibilityIdentifier("audioTracks")
                Button("Subtitles", systemImage: "captions.bubble") { openTracks(.subtitles) }
                    .disabled(engine.controls.subtitles.isEmpty)
                    .accessibilityIdentifier("subtitleTracks")
            }
            .labelStyle(.iconOnly).buttonStyle(.bordered).controlSize(.large)
            .frame(minHeight: 44)
            PlaybackSeekSlider(position: displayedPosition, duration: engine.controls.duration,
                               canSeek: engine.controls.canSeek, onPreview: { value in
                scrubPosition = value
                interaction = UUID()
            }, onSeek: { target in
                engine.seek(to: target)
                interaction = UUID()
            })
            .frame(minHeight: 44)
            HStack {
                Text(verbatim: timestamp(displayedPosition))
                    .accessibilityIdentifier("playbackElapsed")
                Spacer()
                if engine.controls.duration > 0 { Text(verbatim: timestamp(engine.controls.duration)) }
            }.font(.caption.monospacedDigit())
        }
    }

    private func openTracks(_ selector: TrackSelector) {
        trackSelector = selector
        interaction = UUID()
    }

    private func trackButton(_ name: String, id: Int32, selector: TrackSelector) -> some View {
        Button {
            if selector == .audio { engine.selectAudio(id) }
            else { engine.selectSubtitle(id) }
            trackSelector = nil
        } label: {
            HStack {
                Text(verbatim: name.isEmpty ? String(id) : name)
                Spacer()
                if id == (selector == .audio ? engine.controls.selectedAudio : engine.controls.selectedSubtitle) {
                    Image(systemName: "checkmark")
                }
            }
        }
    }

    private func timestamp(_ value: TimeInterval) -> String {
        let seconds = value.isFinite ? Int(max(0, value)) : 0
        if seconds >= 3_600 { return String(format: "%d:%02d:%02d", seconds / 3_600, seconds / 60 % 60, seconds % 60) }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct VLCVideoSurface: UIViewRepresentable {
    let engine: VLCPlaybackEngine
    func makeUIView(context: Context) -> UIView { engine.videoView }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
