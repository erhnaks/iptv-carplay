import SwiftUI

struct PlayerView: View {
    @ObservedObject var playback: PlaybackCoordinator
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: playback.title).font(.headline).lineLimit(2)
                    Text("VLC playback")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close player", systemImage: "xmark.circle.fill") { playback.stop() }
                    .labelStyle(.iconOnly).font(.title2)
                    .accessibilityIdentifier("closePlayer")
            }.padding()
            ZStack {
                Color.black
                VLCVideoSurface(engine: playback.vlc)
                if playback.state == .opening { ProgressView().tint(.white) }
            }
            HStack {
                Text(verbatim: playback.state.text)
                    .accessibilityIdentifier("playbackState")
                Spacer()
                Button(playback.state == .playing ? "Pause" : "Play",
                       systemImage: playback.state == .playing ? "pause.fill" : "play.fill") { playback.toggle() }
                    .buttonStyle(.bordered)
            }.padding()
            if playback.state == .failed {
                Text(verbatim: playback.failureMessage).font(.footnote).foregroundStyle(.secondary).padding(.horizontal).padding(.bottom)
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
