import Foundation
import Darwin

enum BridgeWorker {
    enum Failure: Error { case pipe, incompatibleVideo, stalled }
    struct Clock: Sendable { let position: Double; let ended: Bool; let paused: Bool }
    struct Observations: Sendable {
        var firstBytesAt: TimeInterval?
        var videoIdentifiedAt: TimeInterval?
        var firstKeyframeAt: TimeInterval?
        var firstSegmentAt: TimeInterval?
    }
    struct Progress: Sendable {
        let segments: Int; let duration: Double; let ended: Bool
        let bytes: Int; let videoType: UInt8?
        let streamTypes: [UInt8]
        let observations: Observations
    }

    static func run(fifo: URL, directory: URL, remuxOnly: Bool,
                    clock: @Sendable () async -> Clock,
                    progress: @Sendable (Progress) async -> Void) async throws {
        let fd = open(fifo.path, O_RDONLY | O_NONBLOCK)
        guard fd >= 0 else { throw Failure.pipe }
        defer { close(fd) }
        var segmenter = TransportStreamSegmenter()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        var entries: [BridgePlaylist.Entry] = []
        var target = 2, total = 0, duration: Double = 0, lastData = Date()
        var bytesRead = 0, lastReport = Date.distantPast
        var observations = Observations()
        var obsolete: [String] = []
        func save(_ segment: TransportStreamSegmenter.Segment, ended: Bool) throws {
            try segment.data.write(to: directory.appendingPathComponent(segment.filename), options: .atomic)
            entries.append(.init(index: segment.index, duration: segment.duration))
            total += 1; duration += segment.duration
            target = max(target, Int(ceil(segment.duration - 0.000001)))
            if entries.count > 12 { obsolete.append(entries.removeFirst().filename) }
            let playlist = BridgePlaylist.render(entries, targetDuration: target, ended: ended)
            try Data(playlist.utf8).write(to: directory.appendingPathComponent("index.m3u8"), options: .atomic)
            // Keep three extra files for requests already in flight during playlist rollover.
            while obsolete.count > 3 { try? FileManager.default.removeItem(at: directory.appendingPathComponent(obsolete.removeFirst())) }
        }
        while !Task.isCancelled {
            let count = read(fd, &buffer, buffer.count)
            if count > 0 {
                if observations.firstBytesAt == nil { observations.firstBytesAt = ProcessInfo.processInfo.systemUptime }
                lastData = Date()
                bytesRead += count
                let segments = try segmenter.append(Data(buffer.prefix(count)))
                if observations.videoIdentifiedAt == nil, segmenter.videoStreamType != nil {
                    observations.videoIdentifiedAt = ProcessInfo.processInfo.systemUptime
                }
                if observations.firstKeyframeAt == nil, segmenter.independentStartObserved {
                    observations.firstKeyframeAt = ProcessInfo.processInfo.systemUptime
                }
                if remuxOnly, let type = segmenter.videoStreamType, ![UInt8(0x1b), 0x24].contains(type) { throw Failure.incompatibleVideo }
                for segment in segments {
                    try save(segment, ended: false)
                    if observations.firstSegmentAt == nil { observations.firstSegmentAt = ProcessInfo.processInfo.systemUptime }
                    await progress(.init(segments: total, duration: duration, ended: false,
                                         bytes: bytesRead, videoType: segmenter.videoStreamType, streamTypes: segmenter.streamTypes,
                                         observations: observations))
                }
                if Date().timeIntervalSince(lastReport) >= 1 {
                    lastReport = Date()
                    await progress(.init(segments: total, duration: duration, ended: false,
                                         bytes: bytesRead, videoType: segmenter.videoStreamType, streamTypes: segmenter.streamTypes,
                                         observations: observations))
                }
                // Backpressure bounds both VOD conversion lead and storage. libVLC's
                // file output blocks on the FIFO instead of accumulating a whole movie.
                // Do not pace against an output clock that cannot start yet.
                // Long VOD GOPs can exceed the lead limit before three segments
                // exist, otherwise leaving preparation waiting on itself.
                while total >= 3, !Task.isCancelled {
                    let playback = await clock()
                    if duration - playback.position <= 16 || playback.ended { break }
                    try await Task.sleep(for: .milliseconds(200))
                }
            } else {
                let playback = await clock()
                if playback.ended {
                    let final = segmenter.finish()
                    if observations.firstKeyframeAt == nil, segmenter.independentStartObserved {
                        observations.firstKeyframeAt = ProcessInfo.processInfo.systemUptime
                    }
                    for (index, segment) in final.enumerated() { try save(segment, ended: index == final.count - 1) }
                    if observations.firstSegmentAt == nil, total > 0 { observations.firstSegmentAt = ProcessInfo.processInfo.systemUptime }
                    if final.isEmpty, !entries.isEmpty {
                        try Data(BridgePlaylist.render(entries, targetDuration: target, ended: true).utf8)
                            .write(to: directory.appendingPathComponent("index.m3u8"), options: .atomic)
                    }
                    await progress(.init(segments: total, duration: duration, ended: true,
                                         bytes: bytesRead, videoType: segmenter.videoStreamType, streamTypes: segmenter.streamTypes,
                                         observations: observations))
                    return
                }
                if !playback.paused, Date().timeIntervalSince(lastData) > 60 { throw Failure.stalled }
                try await Task.sleep(for: .milliseconds(40))
            }
        }
    }
}
