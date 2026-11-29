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
