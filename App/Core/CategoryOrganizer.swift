import Foundation

enum ContentKind: String, CaseIterable, Codable, Sendable {
    case live, movie, series

    // Adapted from the reference M3UContentClassifier: explicit metadata wins;
    // conventional Xtream suffixes are evidence, generic channel names are not.
    static func classify(_ entry: M3UEntry) -> Self {
        let explicit = entry.attributes.first { $0.key.caseInsensitiveCompare("tvg-type") == .orderedSame }?.value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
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

struct LibraryCategory: Identifiable, Equatable, Sendable {
    let id: String
    let name: String?
    let count: Int
}

enum CategoryOrganizer {
    static let uncategorized = "uncategorized:"
    static func clean(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func m3uID(_ value: String?) -> String? {
        clean(value).map { "m3u:" + $0.precomposedStringWithCanonicalMapping.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    }

    // Provider category IDs stay distinct even when names match. First provider
    // occurrence wins, order stays stable, missing categories remain browsable.
    static func organize(_ channels: [Channel], provider: [(id: String, name: String)] = []) -> [LibraryCategory] {
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        var order: [String] = []
        var seen = Set<String>()
        for item in provider where seen.insert(item.id).inserted {
            order.append(item.id); names[item.id] = item.name
        }
        for channel in channels {
            let id = channel.categoryID ?? uncategorized
            counts[id, default: 0] += 1
            if id != uncategorized, seen.insert(id).inserted { order.append(id) }
            if names[id] == nil { names[id] = channel.group }
        }
        if counts[uncategorized] != nil { order.append(uncategorized) }
        return order.compactMap { id in
            guard let count = counts[id], count > 0 else { return nil }
            return LibraryCategory(id: id, name: names[id], count: count)
        }
    }
}
