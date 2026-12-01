import CryptoKit
import Foundation
import SQLite3

struct CatalogSnapshot: Sendable {
    let scope: String
    let kind: String
    let generation: String
    let count: Int
    let savedAt: Date
    let categories: [LibraryCategory]
    let warningCount: Int
    let complete: Bool
    let headerAttributes: [String: String]
    var detailMetadata: Data? = nil

    func isFresh(at date: Date = Date()) -> Bool {
        let lifetime: TimeInterval = kind == ContentKind.live.rawValue ? 15 * 60
            : kind.hasPrefix("episodes:") ? 60 * 60 : 6 * 60 * 60
        let age = date.timeIntervalSince(savedAt)
        return complete && age >= 0 && age < lifetime
    }
}

struct CatalogPage: Sendable {
    let channels: [Channel]
    let total: Int
    let nextOffset: Int?
}

/// Rebuildable provider data only. Keychain connections and user preferences remain independent.
/// Synchronous transactions never suspend; all work runs on this actor, away from the UI actor.
actor CatalogStore {
    private let database: CatalogDatabase
    private let key: SymmetricKey
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private struct CountKey: Hashable {
        let generation: String
        let category: String?
        let query: String
    }
    // Immutable generations make totals reusable. Bound memory across searches/accounts.
    private var pageCounts: [CountKey: Int] = [:]
    private var countOrder: [CountKey] = []

    private struct Header: Codable {
        let categories: [LibraryCategory]
        let warningCount: Int
        let complete: Bool
        let headerAttributes: [String: String]
        var detailMetadata: Data? = nil
    }

    init(url: URL, keyData: Data, maximumBytes: Int = 512 * 1024 * 1024) throws {
        guard keyData.count == 32 else { throw CatalogStoreError.corrupt }
        key = SymmetricKey(data: keyData)
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var protectedFolder = folder
        try protectedFolder.setResourceValues(values)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: folder.path)
        #endif
        let database = try CatalogDatabase(url: url, maximumBytes: maximumBytes)
        let version = try database.scalar("PRAGMA user_version")
        guard version == 0 || version == 1 else { throw CatalogStoreError.schema }
        if version == 0 {
            try database.transaction {
                try database.execute("CREATE TABLE snapshots(generation TEXT PRIMARY KEY, scope TEXT NOT NULL, kind TEXT NOT NULL, count INTEGER NOT NULL, saved_at REAL NOT NULL, header BLOB NOT NULL)")
                try database.execute("CREATE INDEX snapshots_scope ON snapshots(scope,kind)")
                try database.execute("CREATE TABLE active(scope TEXT NOT NULL, kind TEXT NOT NULL, generation TEXT NOT NULL REFERENCES snapshots(generation) ON DELETE CASCADE, PRIMARY KEY(scope,kind)) WITHOUT ROWID")
                try database.execute("CREATE TABLE items(generation TEXT NOT NULL REFERENCES snapshots(generation) ON DELETE CASCADE, ordinal INTEGER NOT NULL, title TEXT NOT NULL, group_name TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(generation,ordinal)) WITHOUT ROWID")
                try database.execute("CREATE TABLE memberships(generation TEXT NOT NULL, category TEXT NOT NULL, ordinal INTEGER NOT NULL, PRIMARY KEY(generation,category,ordinal), FOREIGN KEY(generation,ordinal) REFERENCES items(generation,ordinal) ON DELETE CASCADE) WITHOUT ROWID")
                try database.execute("CREATE INDEX memberships_item ON memberships(generation,ordinal)")
                try database.execute("PRAGMA user_version=1")
            }
        }
        try database.execute("CREATE TABLE IF NOT EXISTS resource_lookup(generation TEXT NOT NULL,item TEXT NOT NULL,ordinal INTEGER NOT NULL,PRIMARY KEY(generation,item,ordinal),FOREIGN KEY(generation,ordinal) REFERENCES items(generation,ordinal) ON DELETE CASCADE) WITHOUT ROWID")
        // The primary key cannot seek ordinal without item. Cascades otherwise scan
        // every resource in a generation once for each deleted catalogue item.
        do {
            try database.execute("CREATE INDEX IF NOT EXISTS resource_lookup_item ON resource_lookup(generation,ordinal)")
        } catch CatalogStoreError.capacity {
            // This optional speedup must not block offline reads of a valid cache
            // already at its disk budget. SQLite rolls back the failed DDL.
        }
        try database.execute("CREATE TABLE IF NOT EXISTS resource_indexed(generation TEXT PRIMARY KEY REFERENCES snapshots(generation) ON DELETE CASCADE) WITHOUT ROWID")
        self.database = database
    }

    /// Keyed identity includes exact URL, mode, credentials and output; renaming does not mix or invalidate data.
    func scope(for connection: PlaylistConnection) throws -> String {
        try PlaylistIdentity.scope(for: connection, key: key)
    }

    func episodeKind(seriesID: String) -> String {
        "episodes:" + HMAC<SHA256>.authenticationCode(for: Data(seriesID.utf8), using: key)
            .map { String(format: "%02x", $0) }.joined()
    }

    func snapshot(connection: PlaylistConnection, kind: ContentKind) throws -> CatalogSnapshot? {
        try snapshot(scope: scope(for: connection), kind: kind.rawValue)
    }

    func snapshot(scope: String, kind: String) throws -> CatalogSnapshot? {
        try database.statement("SELECT s.generation,s.count,s.saved_at,s.header FROM active a JOIN snapshots s ON s.generation=a.generation WHERE a.scope=? AND a.kind=?") { statement in
            try database.bind([.text(scope), .text(kind)], to: statement)
            guard try database.step(statement) else { return nil }
            let generation = CatalogDatabase.string(statement, 0)
            let header: Header = try open(CatalogDatabase.data(statement, 3), context: generation + ":header")
            return CatalogSnapshot(scope: scope, kind: kind, generation: generation,
                count: Int(sqlite3_column_int64(statement, 1)), savedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)),
                categories: header.categories, warningCount: header.warningCount, complete: header.complete, headerAttributes: header.headerAttributes, detailMetadata: header.detailMetadata)
        }
    }

    @discardableResult
    func save(_ result: PlaylistImport, connection: PlaylistConnection, kind: ContentKind,
              savingConnection: Bool = false, replacingSavedConnection: Bool = false,
              preservingConnection: PlaylistConnection? = nil, now: Date = Date()) throws -> CatalogSnapshot {
        let scope = try scope(for: connection)
        let preservedScope = try preservingConnection.map { try self.scope(for: $0) }
        let previousCount = try database.scalar("SELECT COALESCE(SUM(s.count),0) FROM active a JOIN snapshots s ON s.generation=a.generation WHERE a.scope=?" + (connection.isXtream ? " AND a.kind=?" : " AND a.kind IN ('live','movie','series')"),
            [.text(scope)] + (connection.isXtream ? [.text(kind.rawValue)] : []))
        try result.validateReplacement(previousCount: previousCount, savingConnection: savingConnection,
                                       replacingSavedConnection: replacingSavedConnection)
        let prepared = try LibraryCatalog.prepare(result, xtream: connection.isXtream)
        let kinds = connection.isXtream ? [kind] : ContentKind.allCases
        try database.transaction {
            for kind in kinds {
                guard let section = prepared[kind] else { throw CatalogStoreError.corrupt }
                try write(scope: scope, kind: kind.rawValue, section: section, complete: result.complete, now: now)
            }
            try prune(scope: scope, preservingScope: preservedScope)
        }
        guard let saved = try snapshot(scope: scope, kind: kind.rawValue) else { throw CatalogStoreError.corrupt }
        return saved
    }

    func saveEpisodes(_ result: PlaylistImport, scope: String, seriesID: String, now: Date = Date()) throws -> CatalogSnapshot {
        let kind = episodeKind(seriesID: seriesID)
        let previous = try snapshot(scope: scope, kind: kind)
        // The episode parser throws for malformed responses. An empty refresh must still retain a populated cache.
        try result.validateReplacement(previousCount: previous?.count ?? 0, savingConnection: false)
        guard result.complete else { throw PlaylistError.providerResponse }
        let detail = result.detailMetadata.flatMap { MediaMetadata.hasMeaningfulDetail($0) ? $0 : nil } ?? previous?.detailMetadata
        let section = try LibrarySection(channels: result.channels, categories: [], warningCount: result.warningCount, detailMetadata: detail)
        try database.transaction {
            try write(scope: scope, kind: kind, section: section, complete: true, now: now)
            try pruneEpisodes(scope: scope)
        }
        guard let saved = try snapshot(scope: scope, kind: kind) else { throw CatalogStoreError.corrupt }
        return saved
    }

    /// A separate zero-row snapshot reuses authenticated headers and atomic promotion without replacing catalogues.
    func movieDetailKind(_ channel: Channel, generation: String) throws -> String {
        let identity = try JSONEncoder().encode([channel.kind.rawValue, generation, String(channel.id), channel.provider?.id ?? ""])
        return "detail:" + HMAC<SHA256>.authenticationCode(for: identity, using: key).map { String(format: "%02x", $0) }.joined()
    }

    func movieDetail(_ channel: Channel, connection: PlaylistConnection, generation: String) throws -> MovieDetailSnapshot? {
        guard let snapshot = try snapshot(scope: scope(for: connection), kind: movieDetailKind(channel, generation: generation)),
              let metadata = snapshot.detailMetadata else { return nil }
        return MovieDetailSnapshot(metadata: metadata, savedAt: snapshot.savedAt)
    }

    func saveMovieDetail(_ data: Data, channel: Channel, connection: PlaylistConnection, generation: String, now: Date = Date()) throws -> MovieDetailSnapshot {
        let data = try MediaMetadata.validMoviePayload(data)
        let scope = try scope(for: connection), kind = try movieDetailKind(channel, generation: generation)
        let section = try LibrarySection(channels: [], categories: [], detailMetadata: data)
        try database.transaction {
            try Task.checkCancellation()
            try write(scope: scope, kind: kind, section: section, complete: true, now: now)
            try database.execute("DELETE FROM snapshots WHERE scope=? AND kind LIKE 'detail:%' AND generation NOT IN(SELECT generation FROM snapshots WHERE scope=? AND kind LIKE 'detail:%' ORDER BY saved_at DESC, rowid DESC LIMIT 128)", [.text(scope), .text(scope)])
        }
        return MovieDetailSnapshot(metadata: data, savedAt: now)
    }

    private func write(scope: String, kind: String, section: LibrarySection, complete: Bool, now: Date) throws {
        let generation = UUID().uuidString
        let header = Header(categories: section.categories, warningCount: section.warningCount,
                            complete: complete, headerAttributes: section.headerAttributes, detailMetadata: section.detailMetadata)
        try database.execute("INSERT INTO snapshots VALUES(?,?,?,?,?,?)", [.text(generation), .text(scope), .text(kind),
            .integer(Int64(section.channels.count)), .real(now.timeIntervalSince1970), .blob(try seal(header, context: generation + ":header"))])
        try database.statement("INSERT INTO items VALUES(?,?,?,?,?)") { itemStatement in
            try database.statement("INSERT INTO memberships VALUES(?,?,?)") { memberStatement in
                try database.statement("INSERT INTO resource_lookup VALUES(?,?,?)") { resourceStatement in
                for (ordinal, channel) in section.channels.enumerated() {
                    try Task.checkCancellation()
                    try autoreleasepool {
                        let payload = try seal(channel, context: generation + ":\(ordinal)")
                        try database.bind([.text(generation), .integer(Int64(ordinal)), .text(channel.name),
                            .text(channel.group ?? ""), .blob(payload)], to: itemStatement)
                        _ = try database.step(itemStatement)
                        try database.bind([.text(generation), .text(try WatchProgressIdentity.key(WatchProgressIdentity(channel), key: key)), .integer(Int64(ordinal))],to:resourceStatement)
                        _ = try database.step(resourceStatement)
                        for category in Set(channel.categoryIDs.isEmpty ? [CategoryOrganizer.uncategorized] : channel.categoryIDs) {
                            try database.bind([.text(generation), .text(category), .integer(Int64(ordinal))], to: memberStatement)
                            _ = try database.step(memberStatement)
                        }
                    }
                }
            }
        }
        }
        try database.execute("INSERT INTO resource_indexed VALUES(?)", [.text(generation)])
        guard try database.scalar("SELECT count(*) FROM items WHERE generation=?", [.text(generation)]) == section.channels.count else {
            throw CatalogStoreError.corrupt
        }
        try database.execute("INSERT INTO active VALUES(?,?,?) ON CONFLICT(scope,kind) DO UPDATE SET generation=excluded.generation",
                             [.text(scope), .text(kind), .text(generation)])
        // Old rows disappear only inside the same successful transaction as promotion.
        try database.execute("DELETE FROM snapshots WHERE scope=? AND kind=? AND generation<>?", [.text(scope), .text(kind), .text(generation)])
    }

    func page(_ snapshot: CatalogSnapshot, categoryID: String? = nil, query: String = "", offset: Int = 0, limit: Int = 100) throws -> CatalogPage {
        guard try database.scalar("SELECT count(*) FROM active WHERE scope=? AND kind=? AND generation=?",
            [.text(snapshot.scope), .text(snapshot.kind), .text(snapshot.generation)]) == 1 else { throw CatalogStoreError.staleSnapshot }
        let offset = max(0, offset), limit = max(1, min(500, limit))
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let category = categoryID.map { id in snapshot.categories.first { $0.id == id }?.contentID ?? id }
        // Keep the category index as the outer loop; SQLite otherwise may scan a whole generation to satisfy ordering.
        let source = category == nil ? "items i" : "memberships m CROSS JOIN items i ON i.generation=m.generation AND i.ordinal=m.ordinal"
        let order = category == nil ? "i.ordinal" : "m.ordinal"
        var predicate = category == nil ? "i.generation=?" : "m.generation=?"
        var bindings: [CatalogValue] = [.text(snapshot.generation)]
        if let category { predicate += " AND m.category=?"; bindings.append(.text(category)) }
        if !search.isEmpty {
            predicate += " AND (harbor_contains(i.title,?) OR harbor_contains(i.group_name,?))"
            bindings += [.text(search), .text(search)]
        }
        let countKey = CountKey(generation: snapshot.generation, category: category, query: search)
        let total: Int
        if category == nil && search.isEmpty { total = snapshot.count }
        else if let cached = pageCounts[countKey] {
            total = cached
            countOrder.removeAll { $0 == countKey }
            countOrder.append(countKey)
        } else {
            total = try database.scalar("SELECT count(*) FROM \(search.isEmpty ? "memberships m" : source) WHERE \(predicate)", bindings)
            if countOrder.count == 64 { pageCounts.removeValue(forKey: countOrder.removeFirst()) }
            pageCounts[countKey] = total
            countOrder.append(countKey)
        }
        let channels = try database.statement("SELECT i.ordinal,i.payload FROM \(source) WHERE \(predicate) ORDER BY \(order) LIMIT ? OFFSET ?") { statement in
            try database.bind(bindings + [.integer(Int64(limit)), .integer(Int64(offset))], to: statement)
            var channels: [Channel] = []
            while try database.step(statement) {
                let ordinal = sqlite3_column_int64(statement, 0)
                channels.append(try open(CatalogDatabase.data(statement, 1), context: snapshot.generation + ":\(ordinal)"))
            }
            return channels
        }
        guard channels.count == min(limit, max(0, total - offset)) else { throw CatalogStoreError.corrupt }
        let next = offset + channels.count
        return CatalogPage(channels: channels, total: total, nextOffset: next < total ? next : nil)
    }

    func resolve(_ identities: [WatchProgressIdentity], snapshot: CatalogSnapshot) throws -> [Channel?] {
        if identities.isEmpty { return [] }
        guard try database.scalar("SELECT count(*) FROM active WHERE scope=? AND kind=? AND generation=?", [.text(snapshot.scope), .text(snapshot.kind), .text(snapshot.generation)]) == 1 else { throw CatalogStoreError.staleSnapshot }
        if try database.scalar("SELECT count(*) FROM resource_indexed WHERE generation=?", [.text(snapshot.generation)]) == 0 {
            try database.transaction {
                try database.statement("INSERT OR IGNORE INTO resource_lookup VALUES(?,?,?)") { insert in
                try database.statement("SELECT ordinal,payload FROM items WHERE generation=? ORDER BY ordinal") { statement in
                    try database.bind([.text(snapshot.generation)],to:statement)
                    while try database.step(statement) {
                        let ordinal = sqlite3_column_int64(statement,0)
                        let channel: Channel = try open(CatalogDatabase.data(statement,1),context:snapshot.generation + ":\(ordinal)")
                        try database.bind([.text(snapshot.generation),.text(try WatchProgressIdentity.key(WatchProgressIdentity(channel),key:key)),.integer(ordinal)],to:insert)
                        _ = try database.step(insert)
                    }
                }
                }
                try database.execute("INSERT INTO resource_indexed VALUES(?)",[.text(snapshot.generation)])
            }
        }
        var result=[Channel?](repeating:nil,count:identities.count)
        for start in stride(from:0,to:identities.count,by:100) {
            let end=min(start+100,identities.count)
            var values:[CatalogValue]=[]
            for index in start..<end { values += [.integer(Int64(index)),.text(try WatchProgressIdentity.key(identities[index],key:key))] }
            let rows=Array(repeating:"(?,?)",count:end-start).joined(separator:",")
            try database.statement("WITH wanted(slot,item) AS(VALUES \(rows)) SELECT w.slot,i.ordinal,i.payload FROM wanted w LEFT JOIN items i ON i.generation=? AND i.ordinal=(SELECT r.ordinal FROM resource_lookup r WHERE r.generation=? AND r.item=w.item ORDER BY r.ordinal LIMIT 1)") { statement in
                try database.bind(values+[.text(snapshot.generation),.text(snapshot.generation)],to:statement)
                while try database.step(statement) {
                    if sqlite3_column_type(statement,2) == SQLITE_NULL { continue }
                    let ordinal=sqlite3_column_int64(statement,1)
                    result[Int(sqlite3_column_int64(statement,0))] = try open(CatalogDatabase.data(statement,2),context:snapshot.generation + ":\(ordinal)")
                }
            }
        }
        return result
    }

    func remove(connection: PlaylistConnection) throws {
        try database.transaction {
            try database.execute("DELETE FROM snapshots WHERE scope=?", [.text(try scope(for: connection))])
        }
    }

    /// Three provider/account scopes and 128 episode lists per scope; SQLite additionally enforces a 512 MiB page budget.
    private func prune(scope: String, preservingScope: String?) throws {
        // Keychain promotion happens after this transaction. A failed/cancelled
        // connection change must never evict the still-saved account's cache.
        let preserved = preservingScope ?? scope
        let otherScopes = preserved == scope ? 2 : 1
        try database.execute("DELETE FROM snapshots WHERE scope NOT IN (?,?) AND scope NOT IN(SELECT scope FROM snapshots WHERE scope NOT IN (?,?) GROUP BY scope ORDER BY MAX(saved_at) DESC LIMIT ?)",
            [.text(scope), .text(preserved), .text(scope), .text(preserved), .integer(Int64(otherScopes))])
        try pruneEpisodes(scope: scope)
    }

    private func pruneEpisodes(scope: String) throws {
        try database.execute("DELETE FROM snapshots WHERE scope=? AND kind LIKE 'episodes:%' AND generation NOT IN(SELECT generation FROM snapshots WHERE scope=? AND kind LIKE 'episodes:%' ORDER BY saved_at DESC LIMIT 128)", [.text(scope), .text(scope)])
    }

    private func seal<T: Encodable>(_ value: T, context: String) throws -> Data {
        guard let data = try AES.GCM.seal(encoder.encode(value), using: key, authenticating: Data(context.utf8)).combined else { throw CatalogStoreError.corrupt }
        return data
    }

    private func open<T: Decodable>(_ data: Data, context: String) throws -> T {
        do { return try decoder.decode(T.self, from: AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key, authenticating: Data(context.utf8))) }
        catch { throw CatalogStoreError.corrupt }
    }
}
