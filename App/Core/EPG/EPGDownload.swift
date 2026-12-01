import Foundation
import zlib

enum EPGError: Error { case invalidGuide, unavailable, capacity }

enum EPGDownload {
    static func load(_ url: URL) async throws -> XMLTVParseResult {
        try await RemoteLoader.withFile(url, maximumBytes: 64 * 1024 * 1024,
                                       accept: "application/xml, text/xml, application/gzip, */*") { file, _ in
            let expanded = try expandedFile(file)
            defer { if expanded != file { try? FileManager.default.removeItem(at: expanded) } }
            let now = Date()
            let guide = XMLTVGuideNormalizer.normalize(XMLTVParser.parse(contentsOf: expanded,
                window: DateInterval(start: now.addingTimeInterval(-6 * 3600), end: now.addingTimeInterval(7 * 86400))))
            try Task.checkCancellation()
            guard guide.isStructurallyValid, !guide.channels.isEmpty, !guide.programmes.isEmpty else { throw EPGError.invalidGuide }
            return guide
        }
    }

    /// URLSession expands HTTP Content-Encoding. Also support raw .xml.gz feeds
    /// using gzip magic bytes, with bounded disk output rather than a Data copy.
    static func expandedFile(_ input: URL, maximumBytes: Int = 128 * 1024 * 1024) throws -> URL {
        let source = try FileHandle(forReadingFrom: input)
        defer { try? source.close() }
        guard try source.read(upToCount: 2) == Data([0x1f, 0x8b]) else { return input }
        try source.seek(toOffset: 0)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xml")
        _ = FileManager.default.createFile(atPath: output.path, contents: nil)
        let destination = try FileHandle(forWritingTo: output)
        defer { try? destination.close() }
        var success = false
        defer { if !success { try? FileManager.default.removeItem(at: output) } }
        var stream = z_stream()
        guard inflateInit2_(&stream, 15 + 32, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw EPGError.invalidGuide }
        defer { inflateEnd(&stream) }
        var total = 0
        var ended = false
        while let chunk = try source.read(upToCount: 64 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            guard !ended else { throw EPGError.invalidGuide }
            try chunk.withUnsafeBytes { bytes in
                stream.next_in = UnsafeMutablePointer(mutating: bytes.bindMemory(to: Bytef.self).baseAddress!)
                stream.avail_in = uInt(chunk.count)
                repeat {
                    var buffer = [UInt8](repeating: 0, count: 64 * 1024)
                    let result = buffer.withUnsafeMutableBytes { bytes -> Int32 in
                        stream.next_out = bytes.bindMemory(to: Bytef.self).baseAddress!
                        stream.avail_out = uInt(bytes.count)
                        return inflate(&stream, Z_NO_FLUSH)
                    }
                    guard result == Z_OK || result == Z_STREAM_END else { throw EPGError.invalidGuide }
                    let count = buffer.count - Int(stream.avail_out)
                    total += count
                    guard total <= maximumBytes else { throw EPGError.capacity }
                    try destination.write(contentsOf: Data(buffer.prefix(count)))
                    if result == Z_STREAM_END {
                        ended = true
                        guard stream.avail_in == 0 else { throw EPGError.invalidGuide }
                        break
                    }
                } while stream.avail_in > 0 || stream.avail_out == 0
            }
        }
        guard ended else { throw EPGError.invalidGuide }
        success = true
        return output
    }
}
