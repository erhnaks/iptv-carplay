import CoreFoundation
import Foundation

/// Source provenance, separate from positional UI identity and display fallbacks.
/// Metadata is untrusted and may contain secrets. Never render or log it wholesale.
final class ProviderRecord: Equatable, Codable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    let id: String?
    let categoryIDs: [String]
    let container: String?
    let originalURL: String?
    let order: Int
    let season: String?
    let episode: String?
    let sourceKey: String?
    let metadata: Data?

    // Share immutable provenance between catalogue/search arrays instead of
    // embedding a large optional value in every Channel, including empty ones.
    init(id: String? = nil, categoryIDs: [String] = [], container: String? = nil, originalURL: String? = nil,
         order: Int, season: String? = nil, episode: String? = nil, sourceKey: String? = nil, metadata: Data? = nil) {
        self.id = id; self.categoryIDs = categoryIDs; self.container = container
        self.originalURL = originalURL; self.order = order; self.season = season
        self.episode = episode; self.sourceKey = sourceKey; self.metadata = metadata
    }

    static func == (lhs: ProviderRecord, rhs: ProviderRecord) -> Bool {
        lhs === rhs || (lhs.id == rhs.id && lhs.categoryIDs == rhs.categoryIDs && lhs.container == rhs.container
            && lhs.originalURL == rhs.originalURL && lhs.order == rhs.order && lhs.season == rhs.season
            && lhs.episode == rhs.episode && lhs.sourceKey == rhs.sourceKey && lhs.metadata == rhs.metadata)
    }

    var description: String { "ProviderRecord(redacted)" }
    var debugDescription: String { description }
}

enum ProviderFields {
    /// Keep numeric identifiers exact; converting NSNumber through Double loses
    /// integers above 2^53. Booleans are flags, never identifier 0/1 aliases.
    static func scalar(_ value: Any?, allowBoolean: Bool = false) -> String? {
        if let value = value as? String {
            return value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value
        }
        guard let number = value as? NSNumber else { return nil }
        if CFGetTypeID(number) == CFBooleanGetTypeID() {
            return allowBoolean ? (number.boolValue ? "true" : "false") : nil
        }
        return number.stringValue
    }

    static func key(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func candidates(_ row: [String: Any], _ names: [String]) -> [(String, Any)] {
        var result: [(String, Any)] = []
        var seen = Set<String>()
        for name in names where row[name] != nil {
            seen.insert(name); result.append((name, row[name]!))
        }
        // This orders field spelling collisions only, never provider records.
        let aliases = Set(names.map(key))
        for name in row.keys.sorted() where !seen.contains(name) && aliases.contains(key(name)) {
            result.append((name, row[name]!))
        }
        return result
    }

    static func value(_ row: [String: Any], _ names: String...) -> String? {
        for name in names {
            if let value = scalar(row[name]) { return value }
        }
        return candidates(row, names).lazy.compactMap { scalar($0.1) }.first
    }

    static func object(_ row: [String: Any], _ names: String...) -> [String: Any] {
        candidates(row, names).lazy.compactMap { $0.1 as? [String: Any] }.first { !$0.isEmpty } ?? [:]
    }

    static func array(_ row: [String: Any], _ names: String...) -> [Any] {
        let values = candidates(row, names).compactMap { $0.1 as? [Any] }
        return values.first { !$0.isEmpty } ?? values.first ?? []
    }

    static func hasContents(_ value: Any) -> Bool {
        if let array = value as? [Any] { return !array.isEmpty }
        if let object = value as? [String: Any] { return !object.isEmpty }
        return false
    }

    static func collection(_ row: [String: Any], names: [String]) -> (String, Any)? {
        let values = candidates(row, names).filter { $0.1 is [Any] || $0.1 is [String: Any] }
        return values.first { hasContents($0.1) } ?? values.first
    }

    static func categoryIDs(_ row: [String: Any]) -> [String] {
        for (_, value) in candidates(row, ["category_id", "categoryId", "category_ids", "categoryIds"]) {
            let values = (value as? [Any]).map { $0.compactMap { scalar($0) } }
                ?? scalar(value).map { [$0] } ?? []
            if !values.isEmpty { return values }
        }
        return []
    }

    static func metadata(_ row: [String: Any]) -> Data? {
        // Foundation's temporary JSON objects otherwise accumulate over an
        // entire large import. Returned Data owns its bytes after pool drain.
        autoreleasepool {
            guard JSONSerialization.isValidJSONObject(row) else { return nil }
            guard let data = try? JSONSerialization.data(withJSONObject: row, options: [.fragmentsAllowed, .sortedKeys]) else { return nil }
            // JSONSerialization can return a tiny payload backed by a much
            // larger growable buffer. Retain only the actual encoded bytes.
            return data.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return Data() }
                return Data(bytes: base, count: bytes.count)
            }
        }
    }

    static func mediaURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              ["http", "https", "rtsp", "rtmp", "rtp", "udp", "srt", "rist"].contains(scheme),
              url.host != nil else { return nil }
        return url
    }

    /// A supplied source always takes precedence. Invalid/unsupported supplied
    /// sources remain retained and unplayable rather than silently rewritten.
    static func source(_ row: [String: Any]) -> (raw: String?, url: URL?) {
        let values = candidates(row, ["direct_source", "directSource", "stream_url", "streamURL", "url"])
            .compactMap { $0.1 as? String }.filter { scalar($0) != nil }
        if let usable = values.first(where: { mediaURL($0) != nil }) {
            return (usable, mediaURL(usable))
        }
        return (values.first, nil)
    }
}
