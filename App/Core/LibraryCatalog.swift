import Foundation

/// A prepared, immutable section. Category selection does not scan the catalogue.
struct LibrarySection: Sendable {
    let generation = UUID().uuidString
    let channels: [Channel]
    let categories: [LibraryCategory]
    let warningCount: Int
    let headerAttributes: [String: String]
    let detailMetadata: Data?
    private let categoryOffsets: [String: [Int]]
    private let categorySources: [String: String]

    init(channels: [Channel], categories: [LibraryCategory], warningCount: Int = 0, headerAttributes: [String: String] = [:], detailMetadata: Data? = nil) throws {
        self.channels = channels
        self.categories = categories
        self.warningCount = warningCount
        self.headerAttributes = headerAttributes
        self.detailMetadata = detailMetadata
        var sources: [String: String] = [:]
        for category in categories { sources[category.id] = category.contentID }
        categorySources = sources
        var offsets: [String: [Int]] = [:]
        for (offset, channel) in channels.enumerated() {
            if offset.isMultiple(of: 256) { try Task.checkCancellation() }
            for id in Set(channel.categoryIDs.isEmpty ? [CategoryOrganizer.uncategorized] : channel.categoryIDs) {
                offsets[id, default: []].append(offset)
            }
        }
        categoryOffsets = offsets
    }

    func matching(categoryID: String?, query: String) throws -> [Channel] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if categoryID == nil && query.isEmpty { return channels }
        let contentID = categoryID.map { categorySources[$0] ?? $0 }
        let offsets = contentID.map { categoryOffsets[$0] ?? [] }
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

    /// Storage fallback still reads only one page; no full matching Channel array.
    func page(categoryID: String?, query: String, offset: Int, limit: Int) throws -> CatalogPage {
        try Task.checkCancellation()
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let contentID = categoryID.map { categorySources[$0] ?? $0 }
        let offsets = contentID.map { categoryOffsets[$0] ?? [] }
        let count = offsets?.count ?? channels.count
        let offset = max(0, offset), limit = max(1, min(500, limit))
        var page: [Channel] = []
        let total: Int
        if query.isEmpty {
            let start = min(offset, count)
            let end = start + min(limit, count - start)
            page = (start..<end).map { channels[offsets?[$0] ?? $0] }
            total = count
        } else {
            var matches = 0
            for position in 0..<count {
                if position.isMultiple(of: 256) { try Task.checkCancellation() }
                let item = channels[offsets?[position] ?? position]
                if item.name.localizedStandardContains(query) || (item.group?.localizedStandardContains(query) ?? false) {
                    if matches >= offset && page.count < limit { page.append(item) }
                    matches += 1
                }
            }
            total = matches
        }
        try Task.checkCancellation()
        let end = min(offset, total) + page.count
        return CatalogPage(channels: page, total: total, nextOffset: end < total ? end : nil)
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
                categories: xtream ? snapshot.categories : CategoryOrganizer.organize(channels), warningCount: snapshot.warningCount,
                headerAttributes: snapshot.headerAttributes)
        }
        return result
    }
}
