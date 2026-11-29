import Foundation

enum PlaybackPreparation: String, CaseIterable, Codable, Sendable {
    case native, repackage, audioOnly, convert

    var displayName: String {
        switch self {
        case .native: String(localized: "Native HLS playback")
        case .repackage: String(localized: "Repackage on iPhone")
        case .audioOnly: String(localized: "Convert audio only · preserve video")
        case .convert: String(localized: "Convert to H.264 on iPhone")
        }
    }

    func streamOutput(destination: String) -> String {
        let output = "std{access=file,mux=ts,dst='\(destination)'}"
        switch self {
        case .native, .repackage: return output
        case .audioOnly:
            // Omitting vcodec preserves compressed video. vcodec=none would
            // remove video entirely, rather than copy it.
            return "transcode{acodec=mp4a,ab=128,channels=2,samplerate=48000,scodec=none}:" + output
        case .convert:
            return "transcode{vcodec=h264,venc=x264{preset=ultrafast,tune=zerolatency,profile=main,keyint=60},vb=2500,fps=30,maxwidth=1280,maxheight=720,acodec=mp4a,ab=128,channels=2,samplerate=48000,scodec=none}:" + output
        }
    }
}

struct StreamCodecProfile: Sendable {
    let video: String
    let audio: [String]

    var preparation: PlaybackPreparation {
        // This bridge produces MPEG-TS HLS. HEVC passthrough requires fMP4 on
        // Apple receivers, so retain HEVC only through the direct-native path.
        guard ["h264", "avc1"].contains(video.lowercased()) else { return .convert }
        return audio.allSatisfy { ["mp4a", "aac"].contains($0.lowercased()) } ? .repackage : .audioOnly
    }

    static func fourCC(_ value: UInt32) -> String {
        String(bytes: (0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }, encoding: .ascii)?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "unknown"
    }

    static func transport(video: UInt8?, streams: [UInt8]) -> StreamCodecProfile? {
        guard let video else { return nil }
        // Private streams can contain AC-3/DTS or subtitles. Conservatively use
        // AAC conversion if their role is not known rather than infer from URL.
        let nonVideo = streams.filter { $0 != video && $0 != 0x15 }
        return .init(video: video == 0x1b ? "h264" : "other",
                     audio: nonVideo.map { $0 == 0x0f ? "mp4a" : "other" })
    }
}

/// External playback can report Playing before media actually starts advancing.
struct PlaybackStartupProgress {
    private var initialPosition: TimeInterval?
    private(set) var hasAdvanced = false

    mutating func observe(isPlaying: Bool, itemReady: Bool, position: TimeInterval) {
        guard !hasAdvanced, isPlaying, itemReady, position.isFinite, position >= 0 else { return }
        if let initialPosition {
            hasAdvanced = position > initialPosition + 0.05
        } else {
            initialPosition = position
        }
    }
}

/// Bounded, forward-only startup choices. Never restart an already playing VOD.
struct AutomaticPlaybackPlan: Sendable {
    private(set) var attempts: [PlaybackPreparation]
    private(set) var hasPlayed = false
    var current: PlaybackPreparation { attempts.last! }

    init(nativeAvailable: Bool) { attempts = [nativeAvailable ? .native : .repackage] }

    mutating func markPlaying() { hasPlayed = true }

    mutating func inspect(_ profile: StreamCodecProfile) -> PlaybackPreparation? {
        guard !hasPlayed else { return nil }
        let desired = profile.preparation
        guard desired == .convert || current == .repackage && desired == .audioOnly else { return nil }
        return advance(desired)
    }

    mutating func failed(sourceFailure: Bool = false, incompatibleVideo: Bool = false) -> PlaybackPreparation? {
        guard !hasPlayed, !sourceFailure else { return nil }
        switch current {
        case .native: return advance(.repackage)
        case .repackage: return advance(incompatibleVideo ? .convert : .audioOnly)
        case .audioOnly: return advance(.convert)
        case .convert: return nil
        }
    }

    private mutating func advance(_ next: PlaybackPreparation) -> PlaybackPreparation? {
        guard !attempts.contains(next) else { return nil }
        attempts.append(next)
        return next
    }
}
