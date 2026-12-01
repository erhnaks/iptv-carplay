import CryptoKit
import Foundation

struct BrowseState: Codable, Equatable, Sendable {
    var categoryID: String?
    var query = ""
    var generation: String?
    var anchorID: Int?
    var pageOffset = 0
    var shelfID: String?
    var posterGrid: PosterGridBookmark?

    func reconciled(categories: [LibraryCategory], generation: String) -> Self {
        var state = self
        if let id = state.categoryID, !categories.contains(where: { $0.id == id }) {
            state.categoryID = nil
            state.anchorID = nil
            state.pageOffset = 0
        }
        if state.generation != generation {
            // Positional channel IDs may change across provider refreshes.
            state.anchorID = nil
            state.pageOffset = 0
            state.posterGrid = nil
        }
        if let id = state.posterGrid?.categoryID, !categories.contains(where: { $0.id == id }) { state.posterGrid = nil }
        if state.posterGrid?.generation != generation { state.posterGrid = nil }
        if let id = state.shelfID, !categories.contains(where: { $0.id == id }) { state.shelfID = nil }
        state.generation = generation
        state.pageOffset = max(0, state.pageOffset / 100 * 100)
        return state
    }
}

struct PosterGridBookmark: Codable, Equatable, Sendable {
    let categoryID: String?
    let query: String
    let generation: String
    let anchorID: Int
    let pageOffset: Int
}

/// User-owned browsing preferences are independent of disposable catalogue eviction.
actor BrowseStateStore {
    private let directory: URL
    private let key: SymmetricKey
    private var latestSequence: [String: UInt64] = [:]

    init(directory: URL, keyData: Data) throws {
        guard keyData.count == 32 else { throw CatalogStoreError.corrupt }
        self.directory = directory
        key = SymmetricKey(data: keyData)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: directory.path)
        #endif
    }

    private func name(connection: PlaylistConnection, kind: ContentKind) throws -> String {
        try PlaylistIdentity.scope(for: connection, key: key) + "." + kind.rawValue
    }

    func load(connection: PlaylistConnection, kind: ContentKind) throws -> BrowseState {
        let name = try name(connection: connection, kind: kind)
        let file = directory.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: file.path) else { return BrowseState() }
        let data = try Data(contentsOf: file)
        return try JSONDecoder().decode(BrowseState.self, from: AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key, authenticating: Data(name.utf8)))
    }

    func save(_ state: BrowseState, connection: PlaylistConnection, kind: ContentKind, sequence: UInt64) throws {
        try Task.checkCancellation()
        let name = try name(connection: connection, kind: kind)
        guard sequence > latestSequence[name, default: 0] else { return }
        guard let data = try AES.GCM.seal(JSONEncoder().encode(state), using: key, authenticating: Data(name.utf8)).combined else { throw CatalogStoreError.corrupt }
        try Task.checkCancellation()
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
        latestSequence[name] = sequence
    }

    func remove(connection: PlaylistConnection, sequence: UInt64) throws {
        for kind in ContentKind.allCases {
            let name = try name(connection: connection, kind: kind)
            let file = directory.appendingPathComponent(name)
            guard sequence >= latestSequence[name, default: 0] else { continue }
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            latestSequence[name] = sequence
        }
    }
}

enum CategorySearch {
    static func matching(_ categories: [LibraryCategory], query: String, unnamedTitle: String) throws -> [LibraryCategory] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        try Task.checkCancellation()
        if query.isEmpty { return categories }
        var matches: [LibraryCategory] = []
        for (index, category) in categories.enumerated() {
            if index.isMultiple(of: 128) { try Task.checkCancellation() }
            if (category.name ?? unnamedTitle).localizedStandardContains(query) { matches.append(category) }
        }
        return matches
    }
}
