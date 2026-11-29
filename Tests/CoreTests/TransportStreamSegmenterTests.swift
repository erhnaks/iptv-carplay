import XCTest
import Darwin
@testable import HarborCore

final class TransportStreamSegmenterTests: XCTestCase {
    private func packet(pid: Int, payload: [UInt8], random: Bool = false) -> Data {
        var bytes: [UInt8] = [0x47, 0x40 | UInt8(pid >> 8), UInt8(pid & 255), random ? 0x30 : 0x10]
        if random { bytes += [1, 0x40] }
        bytes += payload
        bytes += Array(repeating: 0xff, count: 188 - bytes.count)
        return Data(bytes)
    }
    private var tables: Data {
        let pat: [UInt8] = [0, 0, 0xb0, 13, 0, 1, 0xc1, 0, 0, 0, 1, 0xe0, 100, 0, 0, 0, 0]
        let pmt: [UInt8] = [0, 2, 0xb0, 18, 0, 1, 0xc1, 0, 0, 0xe1, 0, 0xf0, 0, 0x1b, 0xe1, 0, 0xf0, 0, 0, 0, 0, 0]
        return packet(pid: 0, payload: pat) + packet(pid: 100, payload: pmt)
    }
    private func video(ticks: Int64, key: Bool) -> Data {
        let pts: [UInt8] = [0x21 | UInt8((ticks >> 29) & 14), UInt8((ticks >> 22) & 255),
                            UInt8((ticks >> 14) & 254) | 1, UInt8((ticks >> 7) & 255), UInt8((ticks << 1) & 254) | 1]
        return packet(pid: 256, payload: [0, 0, 1, 0xe0, 0, 0, 0x80, 0x80, 5] + pts + [0, 0, 1, key ? 0x65 : 0x41], random: key)
    }

    func testChunkedInputCutsOnlyAtKeyframesAndRepeatsProgramTables() throws {
        let input = tables + video(ticks: 0, key: true) + video(ticks: 90_000, key: false)
            + video(ticks: 180_000, key: false) + video(ticks: 270_000, key: true) + video(ticks: 450_000, key: true)
        var parser = TransportStreamSegmenter()
        var segments: [TransportStreamSegmenter.Segment] = []
        for offset in stride(from: 0, to: input.count, by: 17) {
            segments += try parser.append(Data(input[offset..<min(offset + 17, input.count)]))
        }
        segments += parser.finish()
        XCTAssertEqual(segments.map(\.index), [0, 1, 2])
        XCTAssertEqual(segments[0].duration, 3, accuracy: 0.001)
        XCTAssertEqual(segments[1].duration, 2, accuracy: 0.001)
        XCTAssertEqual(parser.videoStreamType, 0x1b)
        XCTAssertEqual(parser.streamTypes, [0x1b])
        for segment in segments {
            XCTAssertEqual(segment.data.count % 188, 0)
            XCTAssertEqual(Data(segment.data.prefix(376)), tables)
        }
    }

    func testWaitsForProgramTablesAndAnIndependentVideoStart() throws {
        var parser = TransportStreamSegmenter()
        XCTAssertTrue(try parser.append(video(ticks: 0, key: true)).isEmpty)
        XCTAssertTrue(parser.finish().isEmpty)
        XCTAssertTrue(try parser.append(tables + video(ticks: 90_000, key: false)).isEmpty)
        XCTAssertTrue(parser.finish().isEmpty)
        _ = try parser.append(video(ticks: 180_000, key: true))
        XCTAssertFalse(parser.finish().isEmpty)
    }

    func testTimestampWrapProducesFinitePositiveDurations() throws {
        var parser = TransportStreamSegmenter()
        let beforeWrap = (Int64(1) << 33) - 90_000
        var output = try parser.append(tables + video(ticks: beforeWrap, key: true) + video(ticks: 90_000, key: true))
        output += parser.finish()
        XCTAssertEqual(output.count, 2)
        XCTAssertEqual(output[0].duration, 2, accuracy: 0.001)
    }

    func testNALKeyframesWithoutTransportRandomAccessFlag() throws {
        var parser = TransportStreamSegmenter()
        // Clear the adaptation random-access bit while preserving H.264 IDR data.
        var first = video(ticks: 0, key: true); first[5] = 0
        var second = video(ticks: 180_000, key: true); second[5] = 0
        var output = try parser.append(tables + first + second)
        output += parser.finish()
        XCTAssertEqual(output.count, 2)
        XCTAssertEqual(output[0].duration, 2, accuracy: 0.001)
    }

    func testPlaylistRolloverAndEndMarker() {
        let entries = [BridgePlaylist.Entry(index: 8, duration: 2.25), .init(index: 9, duration: 3)]
        let live = BridgePlaylist.render(entries, targetDuration: 3, ended: false)
        XCTAssertTrue(live.contains("#EXT-X-MEDIA-SEQUENCE:8\n"))
        XCTAssertTrue(live.contains("#EXT-X-TARGETDURATION:3\n"))
        XCTAssertTrue(live.contains("#EXTINF:2.250000,\nsegment-000008.ts"))
        XCTAssertFalse(live.contains("ENDLIST"))
        XCTAssertTrue(BridgePlaylist.render(entries, targetDuration: 3, ended: true).hasSuffix("#EXT-X-ENDLIST\n"))
    }

    func testWorkerPreparesThreeLongGOPSegmentsBeforePacingAgainstPlayback() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fifo = folder.appendingPathComponent("input.ts")
        XCTAssertEqual(mkfifo(fifo.path, 0o600), 0)
        let observed = SegmentProgress()
        let reader = Task.detached {
            try await BridgeWorker.run(fifo: fifo, directory: folder, remuxOnly: true,
                clock: { .init(position: 0, ended: false, paused: false) },
                progress: { await observed.record($0) })
        }
        defer { reader.cancel() }
        let chunks = [tables] + stride(from: 0, through: 40, by: 10).map {
            video(ticks: Int64($0) * 90_000, key: true)
        }
        let writer = Task.detached {
            var fd: Int32 = -1
            for _ in 0..<100 {
                fd = open(fifo.path, O_WRONLY | O_NONBLOCK)
                if fd >= 0 { break }
                guard errno == ENXIO else { throw POSIXError(.EIO) }
                try await Task.sleep(for: .milliseconds(10))
            }
            guard fd >= 0 else { throw POSIXError(.EIO) }
            defer { close(fd) }
            for chunk in chunks {
                let count = chunk.withUnsafeBytes { write(fd, $0.baseAddress, chunk.count) }
                guard count == chunk.count else { throw POSIXError(.EIO) }
                try await Task.sleep(for: .milliseconds(150))
            }
        }
        do { try await writer.value }
        catch {
            reader.cancel()
            try? await reader.value
            throw error
        }
        for _ in 0..<30 {
            if await observed.count >= 3 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let count = await observed.count
        reader.cancel()
        try? await reader.value
        XCTAssertEqual(count, 3, "Preparation must not wait for playback before its third startup segment exists")
        let observations = await observed.observations
        let bytesAt = try XCTUnwrap(observations.firstBytesAt)
        let videoAt = try XCTUnwrap(observations.videoIdentifiedAt)
        let keyframeAt = try XCTUnwrap(observations.firstKeyframeAt)
        let segmentAt = try XCTUnwrap(observations.firstSegmentAt)
        XCTAssertLessThanOrEqual(bytesAt, videoAt)
        XCTAssertLessThanOrEqual(videoAt, keyframeAt)
        XCTAssertLessThanOrEqual(keyframeAt, segmentAt)
    }
}

private actor SegmentProgress {
    var count = 0
    var observations = BridgeWorker.Observations()
    func record(_ value: BridgeWorker.Progress) {
        count = max(count, value.segments)
        observations = value.observations
    }
}
