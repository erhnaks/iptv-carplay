import AVKit
import SwiftUI

struct PlayerView: View {
    @ObservedObject var playback: PlaybackCoordinator
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: playback.title).font(.headline).lineLimit(2)
                    Text(playback.engineKind == .vlc ? "VLC playback" : playback.engineKind == .compatibility && playback.compatibility.activePreparation != .native ? "Prepared on iPhone" : "Native HLS playback")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close player", systemImage: "xmark.circle.fill") { playback.stop() }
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
                Button(playback.state == .playing ? "Pause" : "Play",
                       systemImage: playback.state == .playing ? "pause.fill" : "play.fill") { playback.toggle() }
                    .buttonStyle(.bordered)
                VideoRoutePicker().frame(width: 44, height: 44)
                    .accessibilityLabel("Choose playback destination")
            }.padding()
            if playback.state == .failed {
                Text(verbatim: playback.failureMessage).font(.footnote).foregroundStyle(.secondary).padding(.horizontal).padding(.bottom)
            }
            if playback.engineKind == .compatibility {
                Text(verbatim: playback.compatibility.message)
                    .font(.footnote).padding(.horizontal)
                if playback.compatibility.activePreparation != .native {
                    Text("Converted playback seeks within the prepared portion of the stream.")
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal).padding(.bottom)
                }
            }
            if playback.destination == .car && playback.engineKind != .compatibility {
                Text(playback.engineKind == .vlc ? "VLC-to-CarPlay video is unproven. Phone video, an audio route, AirPlay audio, and screen mirroring do not establish receiver video delivery. Confirm picture and sound on supported physical hardware." : "The native HLS control diagnoses routing on supported hardware. It doesn't establish general IPTV format support. External playback status alone doesn't prove picture and sound.")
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
