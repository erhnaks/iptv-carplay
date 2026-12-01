// Adapted from native NextGen reference 42660213c7981c93ecef52dba120e9f42d560482.
import Foundation

public struct XMLTVParseResult: Equatable, Sendable {
    public var channels: [XMLTVChannel]
    public var programmes: [XMLTVProgramme]
    public var warnings: [XMLTVParseWarning]

    /// Row warnings are recoverable; document failures cannot replace a working guide.
    public var isStructurallyValid: Bool {
        !warnings.contains { $0.reason == .parserError || $0.reason == .invalidRootElement }
    }

    public init(
        channels: [XMLTVChannel] = [],
        programmes: [XMLTVProgramme] = [],
        warnings: [XMLTVParseWarning] = []
    ) {
        self.channels = channels
        self.programmes = programmes
        self.warnings = warnings
    }
}

public struct XMLTVChannel: Equatable, Codable, Sendable {
    public var id: String
    public var displayNames: [String]

    public init(id: String, displayNames: [String] = []) {
        self.id = id
        self.displayNames = displayNames
    }

    public var epgChannel: EPGChannel {
        EPGChannel(id: id, displayNames: displayNames)
    }
}

public struct XMLTVProgramme: Identifiable, Equatable, Codable, Sendable {
    public var id: String
    public var channelID: String
    public var title: String?
    public var startsAt: Date
    public var endsAt: Date
    public var description: String?
    public var rawStart: String
    public var rawStop: String

    public init(
        id: String,
        channelID: String,
        title: String? = nil,
        startsAt: Date,
        endsAt: Date,
        description: String? = nil,
        rawStart: String,
        rawStop: String
    ) {
        self.id = id
        self.channelID = channelID
        self.title = title
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.description = description
        self.rawStart = rawStart
        self.rawStop = rawStop
    }
}

public struct XMLTVParseWarning: Equatable, Sendable {
    public var line: Int
    public var reason: XMLTVParseWarningReason
    public var context: String?

    public init(line: Int, reason: XMLTVParseWarningReason, context: String? = nil) {
        self.line = line
        self.reason = reason
        self.context = context
    }
}

public enum XMLTVParseWarningReason: Equatable, Sendable {
    case parserError
    case invalidRootElement
    case elementTextTooLarge
    case missingChannelID
    case missingProgrammeChannelID
    case missingProgrammeStart
    case missingProgrammeStop
    case invalidProgrammeStart
    case invalidProgrammeStop
    case invalidProgrammeInterval
    case duplicateChannelID
    case normalizedProgrammeChannelID
    case unknownProgrammeChannelID
    case ambiguousProgrammeChannelID
    case conflictingProgrammeIdentity
}

public enum XMLTVParser {
    public static func parse(_ xml: String) -> XMLTVParseResult {
        guard let data = xml.data(using: .utf8) else {
            return XMLTVParseResult(
                warnings: [.init(line: 1, reason: .parserError, context: "Input is not valid UTF-8.")]
            )
        }

        return parse(data)
    }

    public static func parse(_ data: Data) -> XMLTVParseResult {
        parse(XMLParser(data: data))
    }

    public static func parse(contentsOf fileURL: URL, window: DateInterval? = nil) -> XMLTVParseResult {
        guard let stream = InputStream(url: fileURL) else {
            return XMLTVParseResult(
                warnings: [
                    .init(
                        line: 1,
                        reason: .parserError,
                        context: "Unable to open XMLTV input."
                    )
                ]
            )
        }
        return parse(XMLParser(stream: stream), window: window)
    }

    private static func parse(_ parser: XMLParser, window: DateInterval? = nil) -> XMLTVParseResult {
        let delegate = XMLTVParserDelegate()
        delegate.window = window
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false

        if !parser.parse() {
            delegate.warn(
                .init(
                    line: parser.lineNumber,
                    reason: .parserError,
                    context: parser.parserError?.localizedDescription
                )
            )
        }

        return XMLTVParseResult(
            channels: delegate.channels,
            programmes: delegate.programmes,
            warnings: delegate.warnings
        )
    }
}

private final class XMLTVParserDelegate: NSObject, XMLParserDelegate {
    private static let maximumCapturedTextBytes = 256 * 1_024

    var channels: [XMLTVChannel] = []
    var programmes: [XMLTVProgramme] = []
    var warnings: [XMLTVParseWarning] = []

    func warn(_ warning: XMLTVParseWarning) {
        if warning.reason == .parserError || warning.reason == .invalidRootElement {
            if warnings.count >= 256 { warnings.removeLast() }
            warnings.append(warning)
        } else if warnings.count < 256 { warnings.append(warning) }
    }
    var window: DateInterval?
    private let dates = XMLTVDateParser()


    private var currentChannel: PendingChannel?
    private var currentProgramme: PendingProgramme?
    private var textBuffer = ""
    private var capturedElement: CapturedElement?
    private var capturedTextByteCount = 0
    private var capturedTextExceededLimit = false
    private var parserLineNumber = 1
    private var hasDocumentRoot = false

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if Task.isCancelled || channels.count > 100_000 || programmes.count > 250_000 { parser.abortParsing(); return }
        parserLineNumber = parser.lineNumber
        if !hasDocumentRoot {
            hasDocumentRoot = true
            if elementName != "tv" {
                warn(.init(line: parser.lineNumber, reason: .invalidRootElement))
            }
        }

        switch elementName {
        case "channel":
            currentChannel = PendingChannel(
                id: clean(attributeDict["id"]),
                displayNames: [],
                line: parser.lineNumber
            )
        case "programme":
            currentProgramme = PendingProgramme(
                channelID: clean(attributeDict["channel"]),
                rawStart: clean(attributeDict["start"]),
                rawStop: clean(attributeDict["stop"]),
                title: nil,
                description: nil,
                line: parser.lineNumber
            )
        case "display-name":
            if currentChannel != nil {
                beginCapturing(.channelDisplayName)
            }
        case "title":
            if currentProgramme != nil {
                beginCapturing(.programmeTitle)
            }
        case "desc":
            if currentProgramme != nil {
                beginCapturing(.programmeDescription)
            }
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        foundCharacters string: String
    ) {
        guard capturedElement != nil else {
            return
        }

        let newByteCount = capturedTextByteCount + string.utf8.count
        guard newByteCount <= Self.maximumCapturedTextBytes else {
            capturedTextExceededLimit = true
            return
        }

        capturedTextByteCount = newByteCount
        textBuffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if Task.isCancelled || channels.count > 100_000 || programmes.count > 250_000 { parser.abortParsing(); return }
        parserLineNumber = parser.lineNumber

        switch elementName {
        case "display-name":
            guard capturedElement == .channelDisplayName else {
                return
            }

            if let value = capturedTextValue(elementName: elementName) {
                currentChannel?.displayNames.append(value)
            }
            endCapturing()
        case "title":
            guard capturedElement == .programmeTitle else {
                return
            }

            currentProgramme?.title = capturedTextValue(elementName: elementName)
            endCapturing()
        case "desc":
            guard capturedElement == .programmeDescription else {
                return
            }

            currentProgramme?.description = capturedTextValue(elementName: elementName)
            endCapturing()
        case "channel":
            finishChannel()
            if channels.count > 100_000 { parser.abortParsing() }
        case "programme":
            finishProgramme()
            if programmes.count > 250_000 { parser.abortParsing() }
        default:
            break
        }
    }

    private func finishChannel() {
        guard let channel = currentChannel else {
            return
        }
        defer {
            currentChannel = nil
        }

        guard let id = channel.id else {
            warn(.init(line: channel.line, reason: .missingChannelID))
            return
        }

        channels.append(XMLTVChannel(id: id, displayNames: channel.displayNames))
    }

    private func finishProgramme() {
        guard let programme = currentProgramme else {
            return
        }
        defer {
            currentProgramme = nil
        }

        guard let channelID = programme.channelID else {
            warn(.init(line: programme.line, reason: .missingProgrammeChannelID))
            return
        }

        guard let rawStart = programme.rawStart else {
            warn(.init(line: programme.line, reason: .missingProgrammeStart, context: channelID))
            return
        }

        guard let rawStop = programme.rawStop else {
            warn(.init(line: programme.line, reason: .missingProgrammeStop, context: channelID))
            return
        }

        guard let startsAt = dates.parse(rawStart) else {
            warn(.init(line: programme.line, reason: .invalidProgrammeStart, context: channelID))
            return
        }

        guard let endsAt = dates.parse(rawStop) else {
            warn(.init(line: programme.line, reason: .invalidProgrammeStop, context: channelID))
            return
        }

        guard endsAt > startsAt else {
            // Keep malformed-row diagnostics bounded for massive provider guides.
            if warnings.count < 256 {
                warn(.init(line: programme.line, reason: .invalidProgrammeInterval,
                                      context: String(channelID.prefix(128))))
            }
            return
        }

        if let window, endsAt <= window.start || startsAt >= window.end { return }
        programmes.append(
            XMLTVProgramme(
                id: "\(channelID):\(rawStart):\(rawStop)",
                channelID: channelID,
                title: programme.title,
                startsAt: startsAt,
                endsAt: endsAt,
                description: programme.description,
                rawStart: rawStart,
                rawStop: rawStop
            )
        )
    }

    private func beginCapturing(_ element: CapturedElement) {
        capturedElement = element
        textBuffer = ""
        capturedTextByteCount = 0
        capturedTextExceededLimit = false
    }

    private func endCapturing() {
        capturedElement = nil
        textBuffer = ""
        capturedTextByteCount = 0
        capturedTextExceededLimit = false
    }

    private func capturedTextValue(elementName: String) -> String? {
        guard capturedTextExceededLimit == false else {
            warn(
                .init(
                    line: parserLineNumber,
                    reason: .elementTextTooLarge,
                    context: elementName
                )
            )
            return nil
        }

        return clean(textBuffer)
    }

    private func clean(_ value: String?) -> String? {
        guard let value else {
            return nil
        }

        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }
}

private enum CapturedElement {
    case channelDisplayName
    case programmeTitle
    case programmeDescription
}

private struct PendingChannel {
    var id: String?
    var displayNames: [String]
    var line: Int
}

private struct PendingProgramme {
    var channelID: String?
    var rawStart: String?
    var rawStop: String?
    var title: String?
    var description: String?
    var line: Int
}

private final class XMLTVDateParser {
    private let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }()
    private let formatter: DateFormatter = {
        let value = DateFormatter()
        value.locale = Locale(identifier: "en_US_POSIX")
        value.timeZone = TimeZone(secondsFromGMT: 0)
        value.isLenient = false
        return value
    }()

    func parse(_ value: String) -> Date? {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = cleaned.split(whereSeparator: \.isWhitespace)
        // XMLTV's fixed numeric timestamp is common enough to avoid tens of
        // thousands of DateFormatter calls. Validate Gregorian components so
        // impossible dates cannot silently roll into another programme day.
        if let first = parts.first, first.utf8.count == 14,
           parts.count == 1 || (parts.count == 2 && parts[1].utf8.count == 5) {
            let bytes = Array(first.utf8)
            guard bytes.allSatisfy({ (48...57).contains($0) }) else { return nil }
            func number(_ range: Range<Int>) -> Int { range.reduce(0) { $0 * 10 + Int(bytes[$1] - 48) } }
            var offset = 0
            if parts.count == 2 {
                let zone = Array(parts[1].utf8)
                guard zone[0] == 43 || zone[0] == 45,
                      zone.dropFirst().allSatisfy({ (48...57).contains($0) }) else { return fallback(cleaned) }
                let hours = Int(zone[1] - 48) * 10 + Int(zone[2] - 48)
                let minutes = Int(zone[3] - 48) * 10 + Int(zone[4] - 48)
                guard hours <= 23, minutes <= 59 else { return nil }
                offset = (hours * 3600 + minutes * 60) * (zone[0] == 45 ? -1 : 1)
            }
            let components = DateComponents(year: number(0..<4), month: number(4..<6), day: number(6..<8),
                                            hour: number(8..<10), minute: number(10..<12), second: number(12..<14))
            guard let date = calendar.date(from: components) else { return nil }
            let actual = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            guard actual == components else { return nil }
            return date.addingTimeInterval(TimeInterval(-offset))
        }
        return fallback(cleaned)
    }

    private func fallback(_ cleaned: String) -> Date? {
        formatter.dateFormat = cleaned.contains(" ") ? "yyyyMMddHHmmss Z" : "yyyyMMddHHmmss"
        return formatter.date(from: cleaned)
    }
}
