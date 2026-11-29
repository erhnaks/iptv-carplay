import Foundation

/// A prepared, immutable section. Category selection does not scan the catalogue.
struct LibrarySection: Sendable {
    let channels: [Channel]
    let categories: [LibraryCategory]
    let warningCount: Int
    private let categoryOffsets: [String: [Int]]

    init(channels: [Channel], categories: [LibraryCategory], warningCount: Int = 0) throws {
        self.channels = channels
        self.categories = categories
        self.warningCount = warningCount
        var offsets: [String: [Int]] = [:]
        for (offset, channel) in channels.enumerated() {
            if offset.isMultiple(of: 256) { try Task.checkCancellation() }
            offsets[channel.categoryID ?? CategoryOrganizer.uncategorized, default: []].append(offset)
        }
        categoryOffsets = offsets
    }

    func matching(categoryID: String?, query: String) throws -> [Channel] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if categoryID == nil && query.isEmpty { return channels }
        let offsets = categoryID.map { categoryOffsets[$0] ?? [] }
        var result: [Channel] = []
        // Filtering runs on a detached task; never on SwiftUI's rendering path.
        for position in 0..<(offsets?.count ?? channels.count) {
            if position.isMultiple(of: 256) { try Task.checkCancellation() }
            let item = channels[offsets?[position] ?? position]
            if query.isEmpty || item.name.localizedStandardContains(query)
                || (item.group?.localizedStandardContains(query) ?? false) { result.append(item) }
        }
        try Task.checkCancellation()
        return result
    }
}

enum LibraryCatalog {
    static func prepare(_ snapshot: PlaylistImport, xtream: Bool) throws -> [ContentKind: LibrarySection] {
        var grouped: [ContentKind: [Channel]] = [:]
        for (offset, channel) in snapshot.channels.enumerated() {
            if offset.isMultiple(of: 256) { try Task.checkCancellation() }
            grouped[channel.kind, default: []].append(channel)
        }
        var result: [ContentKind: LibrarySection] = [:]
        for kind in ContentKind.allCases {
            let channels = grouped[kind] ?? []
            result[kind] = try LibrarySection(channels: channels,
                categories: xtream ? snapshot.categories : CategoryOrganizer.organize(channels), warningCount: snapshot.warningCount)
        }
        return result
    }
}
