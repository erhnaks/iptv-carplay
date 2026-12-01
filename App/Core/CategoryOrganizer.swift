import Foundation

enum ContentKind: String, CaseIterable, Codable, Sendable {
    case live, movie, series

    // Adapted from the reference M3UContentClassifier: explicit metadata wins;
    // conventional Xtream suffixes are evidence, generic channel names are not.
    static func classify(_ entry: M3UEntry) -> Self {
        let explicit = entry.tvgType?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let explicit {
            switch explicit {
            case "movie", "film", "vod": return .movie
            case "series", "serie", "tvshow", "episode": return .series
            default: return .live
            }
        }
        let parts = entry.streamURL.path.split(separator: "/")
        if parts.count >= 4 {
            switch parts[parts.count - 4].lowercased() {
            case "movie": return .movie
            case "series": return .series
            case "live": return .live
            default: break
            }
        }
        switch CategoryOrganizer.clean(entry.groupTitle)?.lowercased() {
        case "movies", "films", "vod": return .movie
        case "series", "tv shows", "dizi": return .series
        default: return .live
        }
    }
}

struct LibraryCategory: Identifiable, Equatable, Codable, Sendable {
    let id: String
    let name: String?
    let count: Int
    let contentID: String
    let provider: ProviderRecord?

    init(id: String, name: String?, count: Int, contentID: String? = nil, provider: ProviderRecord? = nil) {
        self.id = id; self.name = name; self.count = count
        self.contentID = contentID ?? id; self.provider = provider
    }
}

enum CategoryOrganizer {
    static let uncategorized = "uncategorized:"
    static func clean(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func m3uID(_ value: String?) -> String? {
        guard let value, clean(value) != nil else { return nil }
        return "m3u:" + identity(value)
    }

    static func providerID(_ value: String) -> String { "provider:" + identity(value) }

    private static func identity(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"))!
    }

    // Keep every supplied category, including empty/conflicting duplicates.
    // Duplicate category records share source-ID membership, without guessing
    // which duplicate the provider intended a stream to belong to.
    static func organize(_ channels: [Channel], provider: [LibraryCategory] = []) -> [LibraryCategory] {
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        var order: [String] = []
        var seen = Set<String>()
        for channel in channels {
            for id in Set(channel.categoryIDs.isEmpty ? [uncategorized] : channel.categoryIDs) {
                counts[id, default: 0] += 1
            }
            for id in channel.categoryIDs where seen.insert(id).inserted {
                order.append(id); names[id] = channel.group
            }
        }
        let supplied = Set(provider.map(\.contentID))
        var result = provider.map {
            LibraryCategory(id: $0.id, name: $0.name, count: counts[$0.contentID, default: 0], contentID: $0.contentID, provider: $0.provider)
        }
        result += order.filter { !supplied.contains($0) }.map {
            LibraryCategory(id: $0, name: names[$0], count: counts[$0, default: 0])
        }
        if let count = counts[uncategorized] { result.append(LibraryCategory(id: uncategorized, name: nil, count: count)) }
        return result
    }
}
