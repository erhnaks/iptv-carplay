import Foundation

/// Segments a single-program MPEG-TS stream at video random-access points.
/// VLC supplies the demux/remux or encoding; this type never decodes media.
struct TransportStreamSegmenter {
    struct Segment: Sendable {
        let index: Int
        let duration: Double
        let data: Data
        var filename: String { String(format: "segment-%06d.ts", index) }
    }
    enum Failure: Error { case segmentTooLarge, invalidProgram }
    private struct Table {
        var bytes = Data()
        var packets = Data()
        mutating func accept(packet: Data, payload: Data, starts: Bool) -> Data? {
            var payload = payload
            if starts {
                guard let pointer = payload.first, payload.count > Int(pointer) + 1 else { return nil }
                payload = Data(payload.dropFirst(Int(pointer) + 1))
                bytes.removeAll(keepingCapacity: true)
                packets.removeAll(keepingCapacity: true)
            }
            guard !payload.isEmpty, !bytes.isEmpty || starts else { return nil }
            bytes.append(payload); packets.append(packet)
            guard bytes.count >= 3 else { return nil }
            let length = 3 + (Int(bytes[1] & 0x0f) << 8 | Int(bytes[2]))
            guard length <= 4096, bytes.count <= 4096 + 188 else {
                bytes.removeAll(keepingCapacity: false); packets.removeAll(keepingCapacity: false)
                return nil
            }
            guard bytes.count >= length else { return nil }
            return Data(bytes.prefix(length))
        }
    }

    let targetDuration: Double
    private var pending = Data()
    private var pat = Table(), pmt = Table()
    private var patPackets = Data(), pmtPackets = Data()
    private var pmtPID: Int?, videoPID: Int?
    private var segment = Data()
    private var unitPackets = Data(), unitPayload = Data()
    private var unitTime: Double?
    private var unitRandomAccess = false
    private var startTime: Double?, lastTime: Double?, lastRawPTS: Int64?
    private var timeline: Double = 0
    private var index = 0
    private(set) var videoStreamType: UInt8?
    private(set) var streamTypes: [UInt8] = []
    private(set) var independentStartObserved = false

    init(targetDuration: Double = 2) { self.targetDuration = targetDuration }

    mutating func append(_ bytes: Data) throws -> [Segment] {
        pending.append(bytes)
        var cursor = 0, result: [Segment] = []
        while pending.count - cursor >= 188 {
            guard pending[cursor] == 0x47 else { cursor += 1; continue }
            // Wait for enough bytes to distinguish a sync byte from corrupt payload.
            if pending.count - cursor >= 376, pending[cursor + 188] != 0x47 { cursor += 1; continue }
            let packet = Data(pending[cursor..<(cursor + 188)])
            cursor += 188
            if let completed = try accept(packet) { result.append(completed) }
        }
        if cursor > 0 { pending = Data(pending.dropFirst(cursor)) }
        return result
    }

    mutating func finish() -> [Segment] {
        var result: [Segment] = []
        if let completed = flushUnit() { result.append(completed) }
        if let startTime, let lastTime, !segment.isEmpty {
            result.append(Segment(index: index, duration: max(0.1, lastTime - startTime + 1.0 / 30), data: segment))
        }
        segment = Data(); self.startTime = nil
        return result
    }

    private mutating func accept(_ packet: Data) throws -> Segment? {
        guard packet[1] & 0x80 == 0 else { return nil } // transport_error_indicator
        let pid = Int(packet[1] & 0x1f) << 8 | Int(packet[2])
        let starts = packet[1] & 0x40 != 0
        let control = (packet[3] >> 4) & 3
        guard control == 1 || control == 3 else { return nil }
        let adaptationLength = control == 3 ? Int(packet[4]) : -1
        let offset = control == 3 ? 5 + adaptationLength : 4
        guard offset < 188 else { return nil }
        let randomAccess = adaptationLength > 0 && packet[5] & 0x40 != 0
        let payload = Data(packet.dropFirst(offset))
        if pid == 0, let table = pat.accept(packet: packet, payload: payload, starts: starts), table.first == 0 {
            patPackets = pat.packets
            var i = 8
            while i + 3 < table.count - 4 {
                if table[i] != 0 || table[i + 1] != 0 {
                    pmtPID = Int(table[i + 2] & 0x1f) << 8 | Int(table[i + 3]); break
                }
                i += 4
            }
        }
        if pid == pmtPID, let table = pmt.accept(packet: packet, payload: payload, starts: starts), table.first == 2 {
            guard table.count >= 16 else { throw Failure.invalidProgram }
            pmtPackets = pmt.packets
            var types: [UInt8] = []
            var i = 12 + (Int(table[10] & 0x0f) << 8 | Int(table[11]))
            while i + 4 < table.count - 4 {
                let type = table[i]
                types.append(type)
                if [UInt8(0x1b), 0x24, 0x02, 0x10].contains(type) {
                    videoPID = Int(table[i + 1] & 0x1f) << 8 | Int(table[i + 2]); videoStreamType = type
                }
                i += 5 + (Int(table[i + 3] & 0x0f) << 8 | Int(table[i + 4]))
            }
            streamTypes = types
        }
        var completed: Segment?
        if pid == videoPID, starts, let raw = Self.pts(payload) {
            completed = flushUnit()
            if let lastRawPTS {
                var delta = raw - lastRawPTS
                let wrap: Int64 = 1 << 33
                if delta < -(wrap / 2) { delta += wrap }
                else if delta > wrap / 2 { delta -= wrap }
                // Reject clock discontinuities instead of emitting invalid HLS durations.
                guard abs(delta) < 90_000 * 60 else { throw Failure.invalidProgram }
                timeline += Double(delta) / 90_000
            }
            self.lastRawPTS = raw
            unitTime = timeline; lastTime = max(lastTime ?? timeline, timeline)
            unitRandomAccess = randomAccess
            unitPackets = Data(); unitPayload = Data()
        }
        if unitTime != nil {
            unitPackets.append(packet)
            if pid == videoPID {
                let header = starts && payload.count >= 9 ? 9 + Int(payload[8]) : 0
                if header < payload.count { unitPayload.append(payload.dropFirst(header)) }
            }
        }
        // A damaged access unit or missing keyframes must not exhaust phone memory.
        guard segment.count + unitPackets.count <= 32 * 1024 * 1024 else { throw Failure.segmentTooLarge }
        return completed
    }

    private mutating func flushUnit() -> Segment? {
        guard let timestamp = unitTime else { return nil }
        var completed: Segment?
        let independent = unitRandomAccess || Self.containsIndependentPicture(unitPayload, streamType: videoStreamType)
        if independent, !patPackets.isEmpty, !pmtPackets.isEmpty {
            independentStartObserved = true
            if let startTime, timestamp - startTime >= targetDuration {
                completed = Segment(index: index, duration: timestamp - startTime, data: segment)
                index += 1; segment = Data(); self.startTime = nil
            }
            if startTime == nil {
                startTime = timestamp
                segment.append(patPackets); segment.append(pmtPackets)
            }
        }
        if startTime != nil { segment.append(unitPackets) }
        unitTime = nil; unitPackets = Data(); unitPayload = Data()
        return completed
    }

    private static func containsIndependentPicture(_ bytes: Data, streamType: UInt8?) -> Bool {
        guard bytes.count >= 4 else { return false }
        // Some muxers omit the TS random-access indicator. Inspect the complete
        // PES access unit, including NAL headers split across packet boundaries.
        var i = 0
        while i + 3 < bytes.count {
            if bytes[i] == 0, bytes[i + 1] == 0, bytes[i + 2] == 1 {
                let type = streamType == 0x24 ? ((bytes[i + 3] >> 1) & 0x3f) : bytes[i + 3] & 0x1f
                if streamType == 0x1b && type == 5 { return true }
                if streamType == 0x24 && (16...21).contains(type) { return true }
                i += 4
            } else { i += 1 }
        }
        return false
    }

    private static func pts(_ payload: Data) -> Int64? {
        guard payload.count >= 14, payload[0] == 0, payload[1] == 0, payload[2] == 1,
              payload[7] & 0x80 != 0, payload[8] >= 5 else { return nil }
        let p = payload
        return Int64(p[9] & 0x0e) << 29 | Int64(p[10]) << 22 | Int64(p[11] & 0xfe) << 14
            | Int64(p[12]) << 7 | Int64(p[13] >> 1)
    }
}

enum BridgePlaylist {
    struct Entry: Sendable {
        let index: Int
        let duration: Double
        var filename: String { String(format: "segment-%06d.ts", index) }
    }
    static func render(_ entries: [Entry], targetDuration: Int, ended: Bool) -> String {
        var lines = ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-INDEPENDENT-SEGMENTS",
                     "#EXT-X-TARGETDURATION:\(max(1, targetDuration))",
                     "#EXT-X-MEDIA-SEQUENCE:\(entries.first?.index ?? 0)"]
        for entry in entries {
            lines.append(String(format: "#EXTINF:%.6f,", locale: Locale(identifier: "en_US_POSIX"), entry.duration))
            lines.append(entry.filename)
        }
        if ended { lines.append("#EXT-X-ENDLIST") }
        return lines.joined(separator: "\n") + "\n"
    }
}
