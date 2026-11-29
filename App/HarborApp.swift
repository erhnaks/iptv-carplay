import SwiftUI

@main
struct HarborApp: App {
    @StateObject private var model = AppModel.shared
    var body: some Scene {
        WindowGroup {
            LibraryView(model: model)
                .modifier(SubscriptionPresentation(model: model))
                .task {
                    #if DEBUG
                    if let raw = ProcessInfo.processInfo.environment["HARBOR_BRIDGE_PREFLIGHT_URL"],
                       let url = raw == "source:last" ? DebugBridgeSource.load() : raw == "fixture:vod"
                        ? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("bridge-fixture.mov")
                        : URL(string: raw) {
                        model.playback.compatibility.deliveryProbeOnly = true
                        if ProcessInfo.processInfo.environment["HARBOR_BRIDGE_PREFLIGHT_ENGINE"] == "phone" {
                            await testPhoneSource(url: url)
                            return
                        }
                        model.playback.compatibility.mode = ProcessInfo.processInfo.environment["HARBOR_BRIDGE_PREFLIGHT_MODE"]
                            .flatMap(CompatibilityPlaybackEngine.Mode.init(rawValue:)) ?? .repackage
                        if ProcessInfo.processInfo.environment["HARBOR_BRIDGE_PREFLIGHT_NATIVE_OUTPUT"] == "1" {
                            model.start()
                            for _ in 0..<200 {
                                if !model.loading && model.playback.carConnected { break }
                                try? await Task.sleep(for: .milliseconds(100))
                            }
                            model.playback.compatibility.deliveryProbeOnly = false
                            model.playback.play(url: url, title: "Source compatibility check", using: .compatibility, destination: .car)
                            return
                        }
                        if let count = ProcessInfo.processInfo.environment["HARBOR_BRIDGE_PREFLIGHT_SWITCHES"].flatMap(Int.init), count > 0 {
                            await testBridgeSwitches(url: url, count: min(count, 12))
                            return
                        }
                        model.playback.compatibility.play(url)
                        if let rawSeconds = ProcessInfo.processInfo.environment["HARBOR_BRIDGE_PREFLIGHT_STOP_AFTER"], let seconds = Double(rawSeconds) {
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(seconds))
                                model.playback.compatibility.stop()
                            }
                        }
                        return
                    }
                    if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                        try? FileManager.default.removeItem(at: documents.appendingPathComponent("bridge-fixture.mov"))
                        try? FileManager.default.removeItem(at: documents.appendingPathComponent("bridge-auto-alternate.mov"))
                    }
                    DebugBridgeSource.clear()
                    #endif
                    model.start()
                }
        }
    }

    #if DEBUG
    @MainActor
    private func testPhoneSource(url: URL) async {
        let player = model.playback.vlc
        player.play(url)
        for _ in 0..<150 {
            if player.state == .playing || player.state == .failed { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .seconds(1))
        let result: [String: Any] = ["state": player.state.text, "readBytes": player.diagnosticReadBytes,
                                    "hasVideoOutput": player.hasLocalVideo]
        if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
           let data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]) {
            try? data.write(to: documents.appendingPathComponent("CarPlayPhoneComparison.json"), options: .atomic)
        }
        player.stop()
    }

    @MainActor
    private func testBridgeSwitches(url: URL, count: Int) async {
        let bridge = model.playback.compatibility
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let fixture = documents.appendingPathComponent("bridge-fixture.mov")
        let hasFixture = FileManager.default.fileExists(atPath: fixture.path)
        let automatic = bridge.mode == .automatic
        let alternate = documents.appendingPathComponent("bridge-auto-alternate.mov")
        let hasAlternate = FileManager.default.fileExists(atPath: alternate.path)
        var results: [[String: Any]] = []
        for index in 0..<count {
            bridge.mode = automatic ? .automatic : index % 2 == 0 ? .repackage : .convert
            let selected = automatic && hasAlternate && index % 2 == 1 ? alternate
                : index % 2 == 1 && hasFixture ? fixture : url
            // Also replace an opening session, before any output is prepared.
            if index > 0 {
                bridge.play(selected)
                try? await Task.sleep(for: .milliseconds(100))
            }
            bridge.play(selected)
            var waited = 0
            while bridge.preparedSegments < 3, bridge.state != .failed, waited < 500, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                waited += 1
            }
            let ready = bridge.preparedSegments >= 3 && bridge.state != .failed
            results.append(["iteration": index + 1, "mode": bridge.mode.rawValue,
                            "activePreparation": bridge.activePreparation.rawValue,
                            "fixture": selected == fixture, "ready": ready,
                            "preparedSegments": bridge.preparedSegments, "packagedBytes": bridge.packagedBytes,
                            "waitMilliseconds": waited * 100, "message": bridge.message])
            if let data = try? JSONSerialization.data(withJSONObject: results, options: [.sortedKeys]) {
                try? data.write(to: documents.appendingPathComponent("CarPlayCompatibilitySwitches.json"), options: .atomic)
            }
            if !ready { break }
            // Let the worker reach backpressure before replacing it.
            try? await Task.sleep(for: .seconds(3))
        }
        bridge.stop()
    }
    #endif
}
