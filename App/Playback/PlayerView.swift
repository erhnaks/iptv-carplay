import AVKit
import SwiftUI

struct PlayerView: View {
    @ObservedObject var playback: PlaybackCoordinator
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: playback.title).font(.headline).lineLimit(2)
                    Text(playback.engineKind == .vlc ? "player.vlc" : "player.native")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("action.close", systemImage: "xmark.circle.fill") { playback.stop() }
                    .labelStyle(.iconOnly).font(.title2)
                    .accessibilityIdentifier("closePlayer")
            }.padding()
            ZStack {
                Color.black
                if playback.engineKind == .vlc { VLCVideoSurface(engine: playback.vlc) }
                else { NativeVideoSurface(engine: playback.native) }
                if playback.state == .opening { ProgressView().tint(.white) }
            }
            HStack {
                Text(verbatim: playback.state.text)
                    .accessibilityIdentifier("playbackState")
                Spacer()
                Button(playback.state == .playing ? "player.pause" : "player.play",
                       systemImage: playback.state == .playing ? "pause.fill" : "play.fill") { playback.toggle() }
                    .buttonStyle(.bordered)
                VideoRoutePicker().frame(width: 44, height: 44)
                    .accessibilityLabel("player.route")
            }.padding()
            if playback.state == .failed {
                Text("player.failureHelp").font(.footnote).foregroundStyle(.secondary).padding(.horizontal).padding(.bottom)
            }
            if playback.destination == .car {
                Text(playback.engineKind == .vlc ? "diagnostics.vlcUnproven" : "diagnostics.nativeScope")
                    .font(.footnote).foregroundStyle(.secondary).padding()
            }
        }
        .background(.background)
    }
}

struct VLCVideoSurface: UIViewRepresentable {
    let engine: VLCPlaybackEngine
    func makeUIView(context: Context) -> UIView { engine.videoView }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct NativeVideoSurface: UIViewControllerRepresentable {
    let engine: NativePlaybackEngine
    func makeUIViewController(context: Context) -> AVPlayerViewController { engine.controller }
    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}
}

struct VideoRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        return picker
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
