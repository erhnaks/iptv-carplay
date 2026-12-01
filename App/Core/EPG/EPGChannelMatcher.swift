// Adapted from native NextGen reference 42660213c7981c93ecef52dba120e9f42d560482.
import Foundation

public struct EPGChannel: Equatable, Sendable {
    public var id: String
    public var displayNames: [String]

    public init(id: String, displayNames: [String] = []) {
        self.id = id
        self.displayNames = displayNames
    }
}

public struct EPGPlaylistChannelCandidate: Equatable, Sendable {
    public var itemIndex: Int
    public var tvgID: String?
    public var tvgName: String?
    public var title: String?

    public init(
        itemIndex: Int,
        tvgID: String? = nil,
        tvgName: String? = nil,
        title: String? = nil
    ) {
        self.itemIndex = itemIndex
        self.tvgID = tvgID
        self.tvgName = tvgName
        self.title = title
    }
}

public enum EPGChannelMatchResult: Equatable, Sendable {
    case matched(EPGChannelMatch)
    case unmatched(EPGChannelMatchUnmatchedReason)
    case ambiguous([EPGChannelMatch])
}

public struct EPGChannelMatch: Equatable, Sendable {
    public var channel: EPGChannel
    public var strategy: EPGChannelMatchStrategy
    public var confidence: Double
    public var matchedValue: String

    public init(
        channel: EPGChannel,
        strategy: EPGChannelMatchStrategy,
        confidence: Double,
        matchedValue: String
    ) {
        self.channel = channel
        self.strategy = strategy
        self.confidence = confidence
        self.matchedValue = matchedValue
    }
}

public enum EPGChannelMatchStrategy: String, Codable, Sendable {
    case exactID
    case normalizedID
    case exactName
    case normalizedName
    case fuzzyName
}

public enum EPGChannelMatchUnmatchedReason: Equatable, Sendable {
    case emptyCandidate
    case noChannels
    case belowFuzzyThreshold(bestScore: Double?)
}

public struct EPGChannelMatchPolicy: Equatable, Sendable {
    public var fuzzyThreshold: Double
    public var ambiguityDelta: Double
    public var allowsFuzzyMatching: Bool

    public init(
        fuzzyThreshold: Double = 0.88,
        ambiguityDelta: Double = 0.03,
        allowsFuzzyMatching: Bool = true
    ) {
        self.fuzzyThreshold = fuzzyThreshold
        self.ambiguityDelta = ambiguityDelta
        self.allowsFuzzyMatching = allowsFuzzyMatching
    }

    public static let bulkImport = EPGChannelMatchPolicy(allowsFuzzyMatching: false)
}

public enum EPGChannelMatcher {
    public struct Index: Sendable {
        private struct FuzzyChannelValue: Sendable {
            var channel: EPGChannel
            var normalizedValue: String
        }

        private let channels: [EPGChannel]
        private let exactIDByValue: [String: [EPGChannel]]
        private let normalizedIDByValue: [String: [EPGChannel]]
        private let exactNameByValue: [String: [EPGChannel]]
        private let normalizedNameByValue: [String: [EPGChannel]]
        private let fuzzyValues: [FuzzyChannelValue]
        private let regionByChannelID: [String: String]

        public init(channels: [EPGChannel]) {
            self.channels = channels
            var exactIDByValue: [String: [EPGChannel]] = [:]
            var normalizedIDByValue: [String: [EPGChannel]] = [:]
            var exactNameByValue: [String: [EPGChannel]] = [:]
            var normalizedNameByValue: [String: [EPGChannel]] = [:]
            var fuzzyValues: [FuzzyChannelValue] = []
            var regionByChannelID: [String: String] = [:]

            for channel in channels {
                // Literal XMLTV IDs are case-sensitive. Normalization is a later,
                // ambiguity-aware tier, never a replacement for exact identity.
                Self.append(channel, to: &exactIDByValue, key: clean(channel.id))
                Self.append(channel, to: &normalizedIDByValue, key: normalizeIdentifier(channel.id))
                let nameRegions = Set(channel.displayNames.compactMap(regionFromName))
                regionByChannelID[channel.id] = regionFromIdentifier(channel.id)
                    ?? (nameRegions.count == 1 ? nameRegions.first : nil)

                for displayName in channel.displayNames {
                    Self.append(channel, to: &exactNameByValue, key: clean(displayName).lowercased())
                }

                for channelValue in channelSearchValues(channel) {
                    for variant in nameVariants(channelValue) {
                        Self.append(channel, to: &normalizedNameByValue, key: variant)
                        fuzzyValues.append(FuzzyChannelValue(channel: channel, normalizedValue: variant))
                    }
                }
            }

            self.exactIDByValue = exactIDByValue
            self.normalizedIDByValue = normalizedIDByValue
            self.exactNameByValue = exactNameByValue
            self.normalizedNameByValue = normalizedNameByValue
            self.fuzzyValues = fuzzyValues
            self.regionByChannelID = regionByChannelID
        }

        public func match(
            candidate: EPGPlaylistChannelCandidate,
            policy: EPGChannelMatchPolicy = EPGChannelMatchPolicy()
        ) -> EPGChannelMatchResult {
            guard !channels.isEmpty else {
                return .unmatched(.noChannels)
            }

            let candidateValues = CandidateValues(candidate: candidate)
            guard !candidateValues.allValues.isEmpty else {
                return .unmatched(.emptyCandidate)
            }

            if let tvgID = candidateValues.tvgID {
                let exactIDMatches = matches(
                    exactIDByValue[clean(tvgID)] ?? [],
                    strategy: .exactID,
                    confidence: 1.0,
                    matchedValue: tvgID
                )
                if let result = deterministicResult(from: exactIDMatches) {
                    return result
                }

                let normalizedIDMatches = matches(
                    normalizedIDByValue[normalizeIdentifier(tvgID)] ?? [],
                    strategy: .normalizedID,
                    confidence: 0.99,
                    matchedValue: tvgID
                )
                if let result = deterministicResult(from: normalizedIDMatches) {
                    return result
                }
            }

            let region = regionFromIdentifier(candidateValues.tvgID)
                ?? candidateValues.nameValues.lazy.compactMap(regionFromName).first
            for candidateValue in candidateValues.nameValues {
                let exactNameMatches = matches(
                    exactNameByValue[clean(candidateValue).lowercased()] ?? [],
                    strategy: .exactName,
                    confidence: 0.98,
                    matchedValue: candidateValue,
                    region: region
                )
                if let result = deterministicResult(from: exactNameMatches) {
                    return result
                }
            }

            for candidateValue in candidateValues.searchValues {
                for variant in nameVariants(candidateValue) {
                    let normalizedMatches = matches(
                        normalizedNameByValue[variant] ?? [],
                        strategy: .normalizedName,
                        confidence: 0.95,
                        matchedValue: candidateValue,
                        region: region
                    )
                    if let result = deterministicResult(from: normalizedMatches) {
                        return result
                    }
                }
            }

            guard policy.allowsFuzzyMatching else {
                return .unmatched(.belowFuzzyThreshold(bestScore: nil))
            }

            let fuzzyMatches = fuzzyMatches(
                candidateValues: candidateValues,
                policy: policy,
                region: region
            )
            guard let bestMatch = fuzzyMatches.first else {
                return .unmatched(.belowFuzzyThreshold(bestScore: nil))
            }

            if fuzzyMatches.count > 1,
               bestMatch.confidence - fuzzyMatches[1].confidence <= policy.ambiguityDelta {
                return .ambiguous(fuzzyMatches.filter { bestMatch.confidence - $0.confidence <= policy.ambiguityDelta })
            }

            return .matched(bestMatch)
        }

        private func fuzzyMatches(
            candidateValues: CandidateValues,
            policy: EPGChannelMatchPolicy,
            region: String?
        ) -> [EPGChannelMatch] {
            var bestByChannelID: [String: EPGChannelMatch] = [:]

            for candidateValue in candidateValues.searchValues {
                for normalizedCandidate in nameVariants(candidateValue) {
                    for fuzzyValue in fuzzyValues {
                        guard compatibleRegion(fuzzyValue.channel, with: region) else { continue }
                        let score = diceCoefficient(normalizedCandidate, fuzzyValue.normalizedValue)
                        guard score >= policy.fuzzyThreshold else {
                            continue
                        }

                        let match = EPGChannelMatch(
                            channel: fuzzyValue.channel,
                            strategy: .fuzzyName,
                            confidence: score,
                            matchedValue: candidateValue
                        )
                        let key = fuzzyValue.channel.id
                        if let existing = bestByChannelID[key],
                           existing.confidence >= score {
                            continue
                        }
                        bestByChannelID[key] = match
                    }
                }
            }

            return bestByChannelID.values.sorted {
                if $0.confidence == $1.confidence {
                    return $0.channel.id < $1.channel.id
                }

                return $0.confidence > $1.confidence
            }
        }

        private func matches(
            _ channels: [EPGChannel],
            strategy: EPGChannelMatchStrategy,
            confidence: Double,
            matchedValue: String,
            region: String? = nil
        ) -> [EPGChannelMatch] {
            unique(channels).filter { compatibleRegion($0, with: region) }.sorted { $0.id < $1.id }.map {
                EPGChannelMatch(
                    channel: $0,
                    strategy: strategy,
                    confidence: confidence,
                    matchedValue: matchedValue
                )
            }
        }

        private func compatibleRegion(_ channel: EPGChannel, with region: String?) -> Bool {
            guard let region, let guideRegion = regionByChannelID[channel.id] else { return true }
            return region == guideRegion
        }

        private func unique(_ channels: [EPGChannel]) -> [EPGChannel] {
            var seen = Set<String>()
            return channels.filter { seen.insert($0.id).inserted }
        }

        private static func append(
            _ channel: EPGChannel,
            to map: inout [String: [EPGChannel]],
            key: String
        ) {
            guard !key.isEmpty else {
                return
            }

            map[key, default: []].append(channel)
        }
    }

    public static func match(
        candidate: EPGPlaylistChannelCandidate,
        channels: [EPGChannel],
        policy: EPGChannelMatchPolicy = EPGChannelMatchPolicy()
    ) -> EPGChannelMatchResult {
        Index(channels: channels).match(candidate: candidate, policy: policy)
    }

    private static func deterministicResult(from matches: [EPGChannelMatch]) -> EPGChannelMatchResult? {
        guard let first = matches.first else {
            return nil
        }

        if matches.count == 1 {
            return .matched(first)
        }

        return .ambiguous(matches)
    }

    private static func clean(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func channelSearchValues(_ channel: EPGChannel) -> [String] {
        ([channel.id] + channel.displayNames).filter {
            !clean($0).isEmpty
        }
    }

    private static func normalizeIdentifier(_ value: String) -> String {
        normalizeTokens(value)
            .filter { !qualityTokens.contains($0) }
            .joined(separator: " ")
    }

    private static func normalizeName(_ value: String) -> String {
        nameTokens(value).joined(separator: " ")
    }

    private static func nameVariants(_ value: String) -> [String] {
        let tokens = nameTokens(value)
        guard !tokens.isEmpty else {
            return []
        }

        // Prefer the complete name, then progressively stripped variants.
        // Set iteration previously let a broad ambiguous key win at random.
        var variants = [tokens.joined(separator: " ")]
        let withoutLeadingRegion = dropLeadingRegionTokens(tokens)
        if withoutLeadingRegion != tokens, !withoutLeadingRegion.isEmpty {
            variants.append(withoutLeadingRegion.joined(separator: " "))
        }

        let withoutTrailingRegion = dropTrailingRegionTokens(tokens)
        if withoutTrailingRegion != tokens, !withoutTrailingRegion.isEmpty {
            variants.append(withoutTrailingRegion.joined(separator: " "))
        }

        let withoutRegions = dropTrailingRegionTokens(withoutLeadingRegion)
        if withoutRegions != tokens, !withoutRegions.isEmpty {
            variants.append(withoutRegions.joined(separator: " "))
        }

        var seen = Set<String>()
        return variants.filter { seen.insert($0).inserted }
    }

    /// Only explicit, recognized suffix/prefix evidence can veto a name fallback.
    /// Unknown/numeric IDs provide no region; exact IDs remain authoritative.
    private static func regionFromIdentifier(_ value: String?) -> String? {
        guard let value, value.contains("."), let suffix = clean(value).split(separator: ".").last else { return nil }
        let region = String(suffix).lowercased()
        return regionTokens.contains(region) ? canonicalRegion(region) : nil
    }

    private static func regionFromName(_ value: String) -> String? {
        let tokens = nameTokens(value)
        guard tokens.count > 1 else { return nil }
        if let first = tokens.first, regionTokens.contains(first) { return canonicalRegion(first) }
        if let last = tokens.last, regionTokens.contains(last) { return canonicalRegion(last) }
        return nil
    }

    private static func canonicalRegion(_ region: String) -> String {
        region == "usa" ? "us" : region
    }

    private static func nameTokens(_ value: String) -> [String] {
        normalizeTokens(value)
            .filter { !qualityTokens.contains($0) }
            .filter { !noiseTokens.contains($0) }
    }

    private static func normalizeTokens(_ value: String) -> [String] {
        let folded = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            .replacingOccurrences(of: "ı", with: "i")
        let allowed = folded.unicodeScalars.map { scalar in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }

        return String(allowed)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    private static func dropLeadingRegionTokens(_ tokens: [String]) -> [String] {
        var tokens = tokens
        while tokens.count > 1, regionTokens.contains(tokens.first ?? "") {
            tokens.removeFirst()
        }
        return tokens
    }

    private static func dropTrailingRegionTokens(_ tokens: [String]) -> [String] {
        var tokens = tokens
        while tokens.count > 1, regionTokens.contains(tokens.last ?? "") {
            tokens.removeLast()
        }
        return tokens
    }

    private static func diceCoefficient(_ left: String, _ right: String) -> Double {
        guard !left.isEmpty, !right.isEmpty else {
            return 0
        }

        if left == right {
            return 1
        }

        let leftBigrams = bigrams(left)
        let rightBigrams = bigrams(right)
        guard !leftBigrams.isEmpty, !rightBigrams.isEmpty else {
            return 0
        }

        var rightCounts: [String: Int] = [:]
        for bigram in rightBigrams {
            rightCounts[bigram, default: 0] += 1
        }

        var intersection = 0
        for bigram in leftBigrams {
            guard let count = rightCounts[bigram], count > 0 else {
                continue
            }

            intersection += 1
            rightCounts[bigram] = count - 1
        }

        return 2.0 * Double(intersection) / Double(leftBigrams.count + rightBigrams.count)
    }

    private static func bigrams(_ value: String) -> [String] {
        let characters = Array(value)
        guard characters.count >= 2 else {
            return []
        }

        return (0..<(characters.count - 1)).map { index in
            String(characters[index...index + 1])
        }
    }

    private static let qualityTokens: Set<String> = [
        "sd",
        "hd",
        "fhd",
        "uhd",
        "4k",
        "8k",
        "h264",
        "x264",
        "h265",
        "x265",
        "hevc"
    ]

    private static let noiseTokens: Set<String> = [
        "backup",
        "bak",
        "test",
        "vip",
        "live",
        "tv"
    ]

    private static let regionTokens: Set<String> = [
        "ae",
        "ar",
        "at",
        "au",
        "be",
        "bg",
        "br",
        "ca",
        "ch",
        "de",
        "dk",
        "es",
        "fi",
        "fr",
        "gr",
        "ie",
        "it",
        "nl",
        "no",
        "pl",
        "pt",
        "ro",
        "se",
        "tr",
        "uk",
        "us",
        "usa"
    ]
}

private struct CandidateValues {
    var tvgID: String?
    var nameValues: [String]

    init(candidate: EPGPlaylistChannelCandidate) {
        tvgID = Self.cleanOptional(candidate.tvgID)
        nameValues = [
            Self.cleanOptional(candidate.tvgName),
            Self.cleanOptional(candidate.title)
        ].compactMap { $0 }
    }

    var allValues: [String] {
        [tvgID].compactMap { $0 } + nameValues
    }

    var searchValues: [String] {
        var seen: Set<String> = []
        return allValues.filter { value in
            seen.insert(value).inserted
        }
    }

    private static func cleanOptional(_ value: String?) -> String? {
        guard let value else {
            return nil
        }

        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }
}
