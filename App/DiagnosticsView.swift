import SwiftUI

struct DiagnosticsView: View {
    @ObservedObject var playback: PlaybackCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var notices = false

    var body: some View {
        NavigationStack {
            List {
                Section("diagnostics.controls") {
                    Button("diagnostics.nativeSample", systemImage: "play.rectangle") {
                        dismiss()
                        // Let the diagnostic sheet close before presenting the player.
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(400))
                            playback.play(url: DiagnosticSample.url, title: String(localized: "diagnostics.sampleTitle"), using: .native)
                        }
                    }.accessibilityIdentifier("nativeSample")
                    Button("diagnostics.vlcSample", systemImage: "play.tv") {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(400))
                            playback.play(url: DiagnosticSample.url, title: String(localized: "diagnostics.sampleTitle"), using: .vlc)
                        }
                    }.accessibilityIdentifier("vlcSample")
                    Text("diagnostics.sampleSource").font(.caption).foregroundStyle(.secondary)
                }
                #if HARBOR_CARPLAY
                Section("diagnostics.session") {
                    LabeledContent("diagnostics.connected", value: yesNo(playback.carConnected))
                    LabeledContent("diagnostics.videoCapability", value: yesNo(playback.carSupportsVideo))
                    LabeledContent("diagnostics.external", value: yesNo(playback.externalPlaybackActive))
                    LabeledContent("diagnostics.localVideo", value: yesNo(playback.localVideo))
                    LabeledContent("diagnostics.audioRoute", value: playback.routeSummary.isEmpty ? String(localized: "diagnostics.none") : playback.routeSummary)
                }
                Section {
                    Text("diagnostics.nativeScope")
                    Text("diagnostics.vlcUnproven")
                    Text("diagnostics.vehicleSupport")
                }
                #endif
                Section {
                    Button("licenses.title") { notices = true }
                    #if HARBOR_CARPLAY
                    Link("diagnostics.appleGuide", destination: URL(string: "https://developer.apple.com/carplay/")!)
                    #endif
                }
            }
            .navigationTitle("diagnostics.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("action.done") { dismiss() } }
            .sheet(isPresented: $notices) { LicensesView() }
        }
    }

    private func yesNo(_ value: Bool) -> String { String(localized: value ? "diagnostics.yes" : "diagnostics.no") }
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
            .navigationTitle("licenses.title")
            .toolbar { Button("action.done") { dismiss() } }
        }
    }
    private func read(_ name: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }
}
