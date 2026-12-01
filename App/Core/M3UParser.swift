// Adapted from app-owned M3UParser.swift at reference commit
// 05c4239f0aab540008c63157cb35f6131a67db9d. No runtime dependency.
import Foundation

public struct M3UPlaylist: Equatable, Sendable {
    public var headerAttributes: [String: String]
    public var entries: [M3UEntry]
    public var warnings: [M3UParseWarning]
    public var warningCounts: [M3UParseWarningReason: Int]
    public var isHLSManifest = false
    public var unannotatedEntryCount = 0

    public init(
        headerAttributes: [String: String] = [:],
        entries: [M3UEntry] = [],
        warnings: [M3UParseWarning] = [],
        warningCounts: [M3UParseWarningReason: Int]? = nil
    ) {
        self.headerAttributes = headerAttributes
        self.entries = entries
        self.warnings = warnings
        self.warningCounts = warningCounts ?? Dictionary(grouping: warnings, by: \.reason).mapValues(\.count)
    }
}

public struct M3UStreamingParseResult: Equatable, Sendable {
    public var headerAttributes: [String: String]
    public var entryCount: Int
    public var warnings: [M3UParseWarning]
    public var warningCounts: [M3UParseWarningReason: Int]
    public var isHLSManifest = false
    public var unannotatedEntryCount = 0

    public init(
        headerAttributes: [String: String] = [:],
        entryCount: Int = 0,
        warnings: [M3UParseWarning] = [],
        warningCounts: [M3UParseWarningReason: Int]? = nil
    ) {
        self.headerAttributes = headerAttributes
        self.entryCount = entryCount
        self.warnings = warnings
        self.warningCounts = warningCounts ?? Dictionary(grouping: warnings, by: \.reason).mapValues(\.count)
    }
}

public struct M3UEntry: Equatable, Sendable {
    public var title: String
    public var streamURL: URL
    public var duration: Double?
    public var attributes: [String: String]
    public var originalURL: String

    public init(
        title: String,
        streamURL: URL,
        duration: Double? = nil,
        attributes: [String: String] = [:],
        originalURL: String? = nil
    ) {
        self.title = title
        self.streamURL = streamURL
        self.duration = duration
        self.attributes = attributes
        self.originalURL = originalURL ?? streamURL.absoluteString
    }

    public var tvgID: String? {
        attributeValue(matching: ["tvg-id", "tvg_id", "tvgid"])
    }

    public var tvgType: String? {
        attributeValue(matching: ["tvg-type", "tvg_type", "tvgtype"])
    }

    public var tvgName: String? {
        attributeValue(matching: ["tvg-name", "tvg_name", "tvgname"])
    }

    public var tvgLogo: String? {
        attributeValue(matching: ["tvg-logo", "tvg_logo", "tvglogo"])
    }

    public var groupTitle: String? {
        attributeValue(matching: ["group-title", "group_title", "grouptitle"])
    }

    private func attributeValue(matching candidateKeys: [String]) -> String? {
        for candidateKey in candidateKeys {
            // Exact spelling wins, then stable lexical case variants. Empty values
            // never suppress a meaningful alias supplied by the provider.
            var bestKey: String?
            var bestValue: String?
            for (key, value) in attributes where key.caseInsensitiveCompare(candidateKey) == .orderedSame {
                guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                if key == candidateKey { return value }
                if bestKey == nil || key < bestKey! {
                    bestKey = key
                    bestValue = value
                }
            }
            if let bestValue { return bestValue }
        }
        return nil
    }
}

public struct M3UParseWarning: Equatable, Sendable {
    public var line: Int
    public var reason: M3UParseWarningReason
    public var context: String?

    public init(line: Int, reason: M3UParseWarningReason, context: String? = nil) {
        self.line = line
        self.reason = reason
        self.context = context
    }
}

public enum M3UParseWarningReason: Hashable, Sendable {
    case missingHeader
    case orphanURL
    case orphanExtinf
    case invalidURL
    case malformedExtinf
    case unsupportedPlaybackDirective
}

public enum M3UFileParseError: Error, Equatable, Sendable {
    case unreadableFile
    case invalidUTF8
}

public enum M3UParser {
    public static let maximumWarningSamples = 256

    public static func parse(_ content: String, baseURL: URL? = nil) -> M3UPlaylist {
        var accumulator = Accumulator(baseURL: baseURL)
        content.enumerateLines { line, _ in
            accumulator.consume(line)
        }
        return accumulator.result()
    }

    public static func parse(
        contentsOf fileURL: URL,
        baseURL: URL? = nil
    ) throws -> M3UPlaylist {
        var accumulator = Accumulator(baseURL: baseURL)
        try BufferedUTF8LineReader.forEachLine(
            in: fileURL
        ) { line in
            accumulator.consume(line)
        }
        return accumulator.result()
    }

    public static func parse(
        contentsOf fileURL: URL,
        baseURL: URL? = nil,
        onEntry: @escaping (M3UEntry) -> Void
    ) throws -> M3UStreamingParseResult {
        var accumulator = Accumulator(
            baseURL: baseURL,
            entryHandler: onEntry
        )
        try BufferedUTF8LineReader.forEachLine(
            in: fileURL
        ) { line in
            accumulator.consume(line)
        }
        return accumulator.streamingResult()
    }

    private static func parseExtinf(_ line: String, lineNumber: Int) -> PendingExtinf? {
        let payload = String(line.dropFirst("#EXTINF:".count))
        guard let commaIndex = firstCommaOutsideQuotes(in: payload) else {
            return nil
        }

        let metadata = String(payload[..<commaIndex])
        let titleStart = payload.index(after: commaIndex)
        let title = String(payload[titleStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedMetadata = parseDurationAndAttributes(metadata)

        return PendingExtinf(
            line: lineNumber,
            title: title,
            duration: parsedMetadata.duration,
            attributes: parsedMetadata.attributes
        )
    }

    private static func parseDurationAndAttributes(_ text: String) -> (duration: Double?, attributes: [String: String]) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (nil, [:])
        }

        guard let firstWhitespace = trimmed.firstIndex(where: \.isWhitespace) else {
            if trimmed.contains("=") {
                return (nil, parseAttributes(trimmed))
            }

            return (Double(trimmed), [:])
        }

        let firstToken = String(trimmed[..<firstWhitespace])
        if firstToken.contains("=") {
            return (nil, parseAttributes(trimmed))
        }

        let attributesStart = trimmed.index(after: firstWhitespace)
        let attributesText = String(trimmed[attributesStart...])

        return (Double(firstToken), parseAttributes(attributesText))
    }

    private static func parseAttributes(_ text: String) -> [String: String] {
        var attributes: [String: String] = [:]
        var index = text.startIndex

        while index < text.endIndex {
            skipWhitespace(in: text, from: &index)
            guard index < text.endIndex else {
                break
            }

            let keyStart = index
            while index < text.endIndex,
                  !text[index].isWhitespace,
                  text[index] != "=" {
                index = text.index(after: index)
            }

            let key = String(text[keyStart..<index])
            skipWhitespace(in: text, from: &index)

            guard index < text.endIndex, text[index] == "=" else {
                skipToken(in: text, from: &index)
                continue
            }

            index = text.index(after: index)
            skipWhitespace(in: text, from: &index)

            let value = parseAttributeValue(text, from: &index)
            if !key.isEmpty {
                attributes[key] = value
            }
        }

        return attributes
    }

    private static func parseAttributeValue(_ text: String, from index: inout String.Index) -> String {
        guard index < text.endIndex else {
            return ""
        }

        if text[index] == "\"" {
            index = text.index(after: index)
            var value = ""

            while index < text.endIndex {
                let character = text[index]

                if character == "\\" {
                    let nextIndex = text.index(after: index)
                    if nextIndex < text.endIndex {
                        value.append(text[nextIndex])
                        index = text.index(after: nextIndex)
                        continue
                    }
                }

                if character == "\"" {
                    index = text.index(after: index)
                    break
                }

                value.append(character)
                index = text.index(after: index)
            }

            return value
        }

        let valueStart = index
        while index < text.endIndex, !text[index].isWhitespace {
            index = text.index(after: index)
        }

        return String(text[valueStart..<index])
    }

    private static func firstCommaOutsideQuotes(in text: String) -> String.Index? {
        var index = text.startIndex
        var isInsideQuotes = false
        var isEscaped = false

        while index < text.endIndex {
            let character = text[index]

            if isEscaped {
                isEscaped = false
            } else if character == "\\" {
                isEscaped = true
            } else if character == "\"" {
                isInsideQuotes.toggle()
            } else if character == ",", !isInsideQuotes {
                return index
            }

            index = text.index(after: index)
        }

        return nil
    }

    private static func resolvedURL(from rawValue: String, baseURL: URL?) -> URL? {
        if let baseURL {
            guard let url = URL(string: rawValue, relativeTo: baseURL)?.absoluteURL,
                  url.scheme?.isEmpty == false else {
                return nil
            }

            return url
        }

        guard let url = URL(string: rawValue),
              url.scheme?.isEmpty == false else {
            return nil
        }

        return url
    }

    private struct Accumulator {
        var baseURL: URL?
        var headerAttributes: [String: String] = [:]
        var entries: [M3UEntry] = []
        var warnings: [M3UParseWarning] = []
        var warningCounts: [M3UParseWarningReason: Int] = [:]
        var pendingExtinf: PendingExtinf?
        var lineNumber = 0
        var sawHeader = false
        var isHLSManifest = false
        var entryCount = 0
        var unannotatedEntryCount = 0
        var entryHandler: ((M3UEntry) -> Void)?

        mutating func consume(_ line: String) {
            lineNumber += 1
            let clean = lineNumber == 1 && line.hasPrefix("\u{FEFF}") ? String(line.dropFirst()) : line
            let trimmed = clean.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return
            }
            if trimmed.hasPrefix("#EXT-X-TARGETDURATION:") || trimmed.hasPrefix("#EXT-X-STREAM-INF:") {
                isHLSManifest = true
            }

            if trimmed.hasPrefix("#EXTM3U") {
                sawHeader = true
                let payload = String(trimmed.dropFirst("#EXTM3U".count))
                headerAttributes = M3UParser.parseAttributes(payload)
                return
            }

            if trimmed.hasPrefix("#EXTINF:") {
                if let pendingExtinf {
                    recordWarning(.init(line: pendingExtinf.line, reason: .orphanExtinf))
                }

                guard let extinf = M3UParser.parseExtinf(trimmed, lineNumber: lineNumber) else {
                    recordWarning(.init(line: lineNumber, reason: .malformedExtinf))
                    pendingExtinf = nil
                    return
                }

                pendingExtinf = extinf
                return
            }

            guard !trimmed.hasPrefix("#") else {
                // Retain safe evidence of unsupported instructions, never raw
                // directive values that may contain credentials or headers.
                let tag = trimmed.uppercased()
                if tag.hasPrefix("#EXT") || tag.hasPrefix("#KODIPROP:") {
                    recordWarning(.init(line: lineNumber, reason: .unsupportedPlaybackDirective))
                }
                return
            }

            let extinf: PendingExtinf
            if let pendingExtinf {
                extinf = pendingExtinf
            } else {
                recordWarning(.init(line: lineNumber, reason: .orphanURL))
                // Plain M3U URLs are valid content without optional EXTINF.
                // Require an explicit scheme here so HTML/error text cannot
                // become an invented relative stream URL.
                guard let supplied = URL(string: trimmed), supplied.scheme != nil, supplied.host != nil else { return }
                extinf = PendingExtinf(line: lineNumber, title: "", duration: nil, attributes: [:])
                unannotatedEntryCount += 1
            }

            guard let streamURL = M3UParser.resolvedURL(
                from: trimmed,
                baseURL: baseURL
            ) else {
                recordWarning(
                    .init(
                        line: lineNumber,
                        reason: .invalidURL,
                        context: "Stream URL must be absolute unless a base URL is supplied."
                    )
                )
                pendingExtinf = nil
                return
            }

            let entry = M3UEntry(
                title: extinf.title,
                streamURL: streamURL,
                duration: extinf.duration,
                attributes: extinf.attributes,
                originalURL: trimmed
            )
            entryCount += 1
            if let entryHandler {
                entryHandler(entry)
            } else {
                entries.append(entry)
            }
            pendingExtinf = nil
        }

        mutating func recordWarning(_ warning: M3UParseWarning) {
            warningCounts[warning.reason, default: 0] += 1
            if warnings.count < M3UParser.maximumWarningSamples { warnings.append(warning) }
        }

        mutating func result() -> M3UPlaylist {
            if !sawHeader {
                recordWarning(.init(line: 1, reason: .missingHeader))
            }
            if let pendingExtinf {
                recordWarning(.init(line: pendingExtinf.line, reason: .orphanExtinf))
            }

            var playlist = M3UPlaylist(
                headerAttributes: headerAttributes,
                entries: entries,
                warnings: warnings,
                warningCounts: warningCounts
            )
            playlist.isHLSManifest = isHLSManifest
            playlist.unannotatedEntryCount = unannotatedEntryCount
            return playlist
        }

        mutating func streamingResult() -> M3UStreamingParseResult {
            let playlist = result()
            var result = M3UStreamingParseResult(
                headerAttributes: playlist.headerAttributes,
                entryCount: entryCount,
                warnings: playlist.warnings,
                warningCounts: playlist.warningCounts
            )
            result.isHLSManifest = playlist.isHLSManifest
            result.unannotatedEntryCount = playlist.unannotatedEntryCount
            return result
        }
    }

    private static func skipWhitespace(in text: String, from index: inout String.Index) {
        while index < text.endIndex, text[index].isWhitespace {
            index = text.index(after: index)
        }
    }

    private static func skipToken(in text: String, from index: inout String.Index) {
        while index < text.endIndex, !text[index].isWhitespace {
            index = text.index(after: index)
        }
    }
}

private struct PendingExtinf {
    var line: Int
    var title: String
    var duration: Double?
    var attributes: [String: String]
}

private enum BufferedUTF8LineReader {
    static func forEachLine(
        in fileURL: URL,
        _ body: (String) throws -> Void
    ) throws {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: fileURL)
        } catch {
            throw M3UFileParseError.unreadableFile
        }
        defer {
            try? handle.close()
        }

        var line = Data()
        var previousWasCR = false
        do {
            try Task.checkCancellation()
            while let chunk = try handle.read(upToCount: 64 * 1_024), !chunk.isEmpty {
                try Task.checkCancellation()
                // Scan each chunk once, appending spans rather than allocating per byte.
                var segmentStart = chunk.startIndex
                for index in chunk.indices {
                    let byte = chunk[index]
                    guard byte == 0x0A || byte == 0x0D else { continue }
                    if byte == 0x0A, previousWasCR, index == segmentStart {
                        previousWasCR = false
                        segmentStart = index + 1
                        continue
                    }
                    line.append(contentsOf: chunk[segmentStart..<index])
                    try Task.checkCancellation()
                    try consumeLine(line, body)
                    line.removeAll(keepingCapacity: true)
                    previousWasCR = byte == 0x0D
                    segmentStart = index + 1
                }
                if segmentStart < chunk.endIndex {
                    line.append(contentsOf: chunk[segmentStart...])
                    previousWasCR = false
                }
            }
            try Task.checkCancellation()
            if !line.isEmpty { try consumeLine(line, body) }
            try Task.checkCancellation()
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as M3UFileParseError {
            throw error
        } catch {
            throw M3UFileParseError.unreadableFile
        }
    }

    private static func consumeLine(
        _ data: some DataProtocol,
        _ body: (String) throws -> Void
    ) throws {
        try autoreleasepool {
            guard let line = String(data: Data(data), encoding: .utf8) else {
                throw M3UFileParseError.invalidUTF8
            }
            try body(line)
        }
    }
}
