import CryptoKit
import Foundation
import SQLite3

/// Resource identity survives catalogue refresh/reordering. Exact duplicate resources share history;
/// conflicting IDs with different supplied sources/containers remain distinct. No title guessing.
struct WatchProgressIdentity: Codable, Hashable, Sendable {
    let kind: ContentKind
    let isSeries: Bool
    let providerID: String?
    let source: String?
    let container: String?
    let season: String?
    let episode: String?

    static func key(_ item: Self, parent: Self? = nil, key: SymmetricKey) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return HMAC<SHA256>.authenticationCode(for: try encoder.encode([item] + (parent.map { [$0] } ?? [])), using: key)
            .map { String(format: "%02x", $0) }.joined()
    }

    init(_ channel: Channel) {
        kind = channel.kind
        isSeries = channel.seriesID != nil
        providerID = channel.seriesID ?? channel.provider?.id
        source = channel.provider?.originalURL ?? (providerID == nil ? channel.url?.absoluteString : nil)
        container = channel.provider?.container
        season = channel.provider?.season
        episode = channel.provider?.episode
    }
}

struct WatchProgressRequest: Equatable, Sendable {
    let connection: PlaylistConnection
    let item: WatchProgressIdentity
    let series: WatchProgressIdentity?
    let ordinal: Int

    init(channel: Channel, connection: PlaylistConnection, series: Channel? = nil) {
        self.connection = connection
        item = WatchProgressIdentity(channel)
        self.series = series.map(WatchProgressIdentity.init)
        ordinal = channel.id
    }
}

struct WatchProgress: Codable, Equatable, Sendable {
    let position: TimeInterval
    let duration: TimeInterval
    let completed: Bool
    let item: WatchProgressIdentity
    let ordinal: Int

    var fraction: Double { min(1, max(0, position / duration)) }
    // A watched mark must not discard a saved position. Only a confirmed end has no remaining media.
    var resumePosition: TimeInterval? { position > 0 && position < duration ? position : nil }

    static func recording(position: TimeInterval, duration: TimeInterval, request: WatchProgressRequest,
                          intentionalSeek: Bool = false) -> Self? {
        guard position.isFinite, duration.isFinite, position >= 0, (position > 0 || intentionalSeek), duration > 0,
              request.item.kind != .live else { return nil }
        let position = min(position, duration)
        return Self(position: position, duration: duration, completed: position / duration >= 0.95,
                    item: request.item, ordinal: request.ordinal)
    }
}

/// Durable user state, independent of disposable catalogue generations and eviction.
/// Opening, hashing, encryption and SQL run only on this actor, never the UI actor.
actor WatchProgressStore {
    private let location: URL?
    private let suppliedKey: Data?
    private var database: CatalogDatabase?
    private var key: SymmetricKey?

    init(url: URL? = nil, keyData: Data? = nil) {
        location = url; suppliedKey = keyData
    }

    private func open() throws -> (CatalogDatabase, SymmetricKey) {
        if let database, let key { return (database, key) }
        let keyData = try suppliedKey ?? CatalogKey.loadOrCreate()
        guard keyData.count == 32 else { throw CatalogStoreError.corrupt }
        let url = try location ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true).appendingPathComponent("WatchHistory/progress-v1.sqlite")
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: folder.path)
        #endif
        let db = try CatalogDatabase(url: url, maximumBytes: 128 * 1024 * 1024)
        let version = try db.scalar("PRAGMA user_version")
        guard version >= 0 && version <= 3 else { throw CatalogStoreError.schema }
        let key = SymmetricKey(data: keyData)
        if version == 0 {
            try db.transaction {
                try db.execute("CREATE TABLE metadata(name TEXT PRIMARY KEY,payload BLOB NOT NULL) WITHOUT ROWID")
                guard let check = try AES.GCM.seal(Data("watch-history-v1".utf8), using: key,
                    authenticating: Data("key-check".utf8)).combined else { throw CatalogStoreError.corrupt }
                try db.execute("INSERT INTO metadata(name,payload) VALUES('key-check',?)", [.blob(check)])
                try db.execute("CREATE TABLE progress(scope TEXT NOT NULL,item TEXT NOT NULL,payload BLOB NOT NULL,PRIMARY KEY(scope,item)) WITHOUT ROWID")
                try db.execute("CREATE TABLE series(scope TEXT NOT NULL,item TEXT NOT NULL,target TEXT NOT NULL,PRIMARY KEY(scope,item),FOREIGN KEY(scope,target) REFERENCES progress(scope,item)) WITHOUT ROWID")
                try db.execute("PRAGMA user_version=1")
            }
        }
        try db.statement("SELECT payload FROM metadata WHERE name='key-check'") { statement in
            guard try db.step(statement) else { throw CatalogStoreError.corrupt }
            let check = try AES.GCM.open(AES.GCM.SealedBox(combined: CatalogDatabase.data(statement, 0)),
                using: key, authenticating: Data("key-check".utf8))
            guard check == Data("watch-history-v1".utf8) else { throw CatalogStoreError.corrupt }
        }
        if version < 2 {
            try db.transaction {
                try db.execute("CREATE TABLE favourites(scope TEXT NOT NULL,kind TEXT NOT NULL,item TEXT NOT NULL,rank INTEGER NOT NULL,payload BLOB NOT NULL,PRIMARY KEY(scope,kind,item)) WITHOUT ROWID")
                try db.execute("CREATE INDEX favourites_order ON favourites(scope,kind,rank,item)")
                try db.execute("CREATE INDEX series_target ON series(scope,target)")
                try db.execute("CREATE TABLE history_epoch(scope TEXT NOT NULL,item TEXT NOT NULL,epoch INTEGER NOT NULL,PRIMARY KEY(scope,item)) WITHOUT ROWID")
                try db.execute("PRAGMA user_version=2")
            }
        }
        if version < 3 {
            try db.transaction {
                try db.execute("CREATE TABLE recents(scope TEXT NOT NULL,kind TEXT NOT NULL,item TEXT NOT NULL,target TEXT NOT NULL,rank INTEGER NOT NULL,payload BLOB NOT NULL,PRIMARY KEY(scope,kind,item)) WITHOUT ROWID")
                try db.execute("CREATE INDEX recents_order ON recents(scope,kind,rank DESC,item)")
                try db.execute("CREATE INDEX recents_target ON recents(scope,target)")
                try db.execute("PRAGMA user_version=3")
            }
        }
        database = db; self.key = key
        return (db, key)
    }

    private func identifier(_ item: WatchProgressIdentity, parent: WatchProgressIdentity? = nil, key: SymmetricKey) throws -> String {
        try WatchProgressIdentity.key(item, parent: parent, key: key)
    }

    /// One indexed batch query per <=100 requested items, including series' latest episode.
    func load(_ requests: [WatchProgressRequest]) throws -> [WatchProgress?] {
        guard !requests.isEmpty else { return [] }
        let (db, key) = try open()
        var result = [WatchProgress?](repeating: nil, count: requests.count)
        for start in stride(from: 0, to: requests.count, by: 100) {
            let end = min(start + 100, requests.count)
            var values: [CatalogValue] = []
            for index in start..<end {
                let request = requests[index]
                values += [.integer(Int64(index)), .text(try PlaylistIdentity.scope(for: request.connection, key: key)),
                           .text(try identifier(request.item, parent: request.series, key: key))]
            }
            try db.statement(Self.batchQuery(count: end - start)) { statement in
                try db.bind(values, to: statement)
                while try db.step(statement) {
                    let context = CatalogDatabase.string(statement, 1) + ":" + CatalogDatabase.string(statement, 2)
                    let bytes = try AES.GCM.open(AES.GCM.SealedBox(combined: CatalogDatabase.data(statement, 3)),
                                                 using: key, authenticating: Data(context.utf8))
                    let progress = try JSONDecoder().decode(WatchProgress.self, from: bytes)
                    guard progress.position.isFinite, progress.duration.isFinite, progress.position >= 0,
                          progress.duration > 0, progress.position <= progress.duration else { throw CatalogStoreError.corrupt }
                    result[Int(sqlite3_column_int64(statement, 0))] = progress
                }
            }
        }
        return result
    }

    static func batchQuery(count: Int) -> String {
        let rows = Array(repeating: "(?,?,?)", count: count).joined(separator: ",")
        return "WITH wanted(slot,scope,item) AS (VALUES \(rows)) SELECT w.slot,p.scope,p.item,p.payload FROM wanted w LEFT JOIN series s ON s.scope=w.scope AND s.item=w.item JOIN progress p ON p.scope=w.scope AND p.item=COALESCE(s.target,w.item)"
    }

    @discardableResult
    func save(_ progress: WatchProgress, for request: WatchProgressRequest, ticket: HistoryTicket? = nil) throws -> Bool {
        guard progress.item == request.item,
              let valid = WatchProgress.recording(position: progress.position, duration: progress.duration, request: request, intentionalSeek: true),
              valid == progress else { throw CatalogStoreError.corrupt }
        let (db, key) = try open()
        let scope = try PlaylistIdentity.scope(for: request.connection, key: key)
        let item = try identifier(request.item, parent: request.series, key: key)
        let payload = try AES.GCM.seal(JSONEncoder().encode(progress), using: key,
                                      authenticating: Data((scope + ":" + item).utf8)).combined
        guard let payload else { throw CatalogStoreError.corrupt }
        return try db.transaction {
            if let ticket, try historyTicket(request) != ticket { return false }
            try db.execute("INSERT INTO progress(scope,item,payload) VALUES(?,?,?) ON CONFLICT(scope,item) DO UPDATE SET payload=excluded.payload",
                           [.text(scope), .text(item), .blob(payload)])
            if let series = request.series {
                try db.execute("INSERT INTO series(scope,item,target) VALUES(?,?,?) ON CONFLICT(scope,item) DO UPDATE SET target=excluded.target",
                               [.text(scope), .text(try identifier(series, key: key)), .text(item)])
            }
            return true
        }
    }
    func historyTicket(_ request: WatchProgressRequest) throws -> HistoryTicket {
        let (db, key) = try open()
        let scope = try PlaylistIdentity.scope(for: request.connection, key: key)
        let item = try identifier(request.item, parent: request.series, key: key)
        return HistoryTicket(account: try db.scalar("SELECT epoch FROM history_epoch WHERE scope=? AND item='*'", [.text(scope)]),
                             item: try db.scalar("SELECT epoch FROM history_epoch WHERE scope=? AND item=?", [.text(scope), .text(item)]))
    }

    func beginHistory(_ request: WatchProgressRequest) throws -> (WatchProgress?, HistoryTicket) {
        (try load([request])[0], try historyTicket(request))
    }

    func removeHistory(_ request: WatchProgressRequest?, connection: PlaylistConnection) throws {
        let (db, key) = try open()
        let scope = try PlaylistIdentity.scope(for: connection, key: key)
        try db.transaction {
            var item = "*"
            if let request {
                guard request.connection == connection else { throw CatalogStoreError.corrupt }
                item = try identifier(request.item, parent: request.series, key: key)
                if request.item.isSeries {
                    item = try db.statement("SELECT target FROM recents WHERE scope=? AND kind=? AND item=? UNION ALL SELECT target FROM series WHERE scope=? AND item=? LIMIT 1") { statement in
                        try db.bind([.text(scope), .text(request.item.kind.rawValue), .text(item), .text(scope), .text(item)], to: statement)
                        return try db.step(statement) ? CatalogDatabase.string(statement, 0) : item
                    }
                }
            }
            try db.execute("INSERT INTO history_epoch VALUES(?,?,1) ON CONFLICT(scope,item) DO UPDATE SET epoch=epoch+1", [.text(scope), .text(item)])
            if request == nil {
                try db.execute("DELETE FROM recents WHERE scope=?", [.text(scope)])
                try db.execute("DELETE FROM series WHERE scope=?", [.text(scope)])
                try db.execute("DELETE FROM progress WHERE scope=?", [.text(scope)])
            } else {
                try db.execute("DELETE FROM recents WHERE scope=? AND target=?", [.text(scope), .text(item)])
                // Legacy rows have no reliable parent/recency; clear affected pointers, preserve other episode history.
                try db.execute("DELETE FROM series WHERE scope=? AND target=?", [.text(scope), .text(item)])
                try db.execute("DELETE FROM progress WHERE scope=? AND item=?", [.text(scope), .text(item)])
            }
        }
    }

    /// Only confirmed playback creates recency. Existing progress has no trustworthy visit order.
    func recordRecent(_ request: WatchProgressRequest, ticket: HistoryTicket) throws -> Bool {
        let (db, key) = try open()
        let scope = try PlaylistIdentity.scope(for: request.connection, key: key)
        let identity = request.series ?? request.item
        let item = try identifier(identity, key: key)
        let target = try identifier(request.item, parent: request.series, key: key)
        guard let payload = try AES.GCM.seal(JSONEncoder().encode(identity), using: key,
            authenticating: Data((scope + ":recent:" + item).utf8)).combined else { throw CatalogStoreError.corrupt }
        return try db.transaction {
            guard try historyTicket(request) == ticket else { return false }
            let rank = try db.scalar("SELECT COALESCE(MAX(rank),-1)+1 FROM recents WHERE scope=? AND kind=?", [.text(scope), .text(identity.kind.rawValue)])
            try db.execute("INSERT INTO recents VALUES(?,?,?,?,?,?) ON CONFLICT(scope,kind,item) DO UPDATE SET target=excluded.target,rank=excluded.rank,payload=excluded.payload",
                [.text(scope), .text(identity.kind.rawValue), .text(item), .text(target), .integer(Int64(rank)), .blob(payload)])
            return true
        }
    }

    func recents(connection: PlaylistConnection, kind: ContentKind, offset: Int = 0, limit: Int = 100) throws -> [RecentBookmark] {
        let (db, key) = try open()
        let scope = try PlaylistIdentity.scope(for: connection, key: key)
        return try db.statement("SELECT item,payload FROM recents WHERE scope=? AND kind=? ORDER BY rank DESC,item LIMIT ? OFFSET ?") { statement in
            try db.bind([.text(scope), .text(kind.rawValue), .integer(Int64(max(1,min(limit,101)))), .integer(Int64(max(0,offset)))], to: statement)
            var result: [RecentBookmark] = []
            while try db.step(statement) {
                let item = CatalogDatabase.string(statement, 0)
                let bytes = try AES.GCM.open(AES.GCM.SealedBox(combined: CatalogDatabase.data(statement, 1)), using: key,
                    authenticating: Data((scope + ":recent:" + item).utf8))
                result.append(RecentBookmark(id: item, identity: try JSONDecoder().decode(WatchProgressIdentity.self, from: bytes)))
            }
            return result
        }
    }

    func collectionCounts(connection: PlaylistConnection, kind: ContentKind) throws -> (recent: Int, favourites: Int) {
        let (db, key) = try open()
        let scope = try PlaylistIdentity.scope(for: connection, key: key)
        let bindings: [CatalogValue] = [.text(scope), .text(kind.rawValue)]
        return (try db.scalar("SELECT count(*) FROM recents WHERE scope=? AND kind=?", bindings),
                try db.scalar("SELECT count(*) FROM favourites WHERE scope=? AND kind=?", bindings))
    }

    func removeRecent(_ bookmark: RecentBookmark, connection: PlaylistConnection, kind: ContentKind) throws {
        let (db, key) = try open()
        let scope = try PlaylistIdentity.scope(for: connection, key: key)
        try db.transaction {
            let target: String? = try db.statement("SELECT target FROM recents WHERE scope=? AND kind=? AND item=?") { statement in
                try db.bind([.text(scope), .text(kind.rawValue), .text(bookmark.id)], to: statement)
                return try db.step(statement) ? CatalogDatabase.string(statement, 0) : nil
            }
            guard let target else { return }
            try db.execute("INSERT INTO history_epoch VALUES(?,?,1) ON CONFLICT(scope,item) DO UPDATE SET epoch=epoch+1", [.text(scope), .text(target)])
            try db.execute("DELETE FROM recents WHERE scope=? AND target=?", [.text(scope), .text(target)])
            try db.execute("DELETE FROM series WHERE scope=? AND target=?", [.text(scope), .text(target)])
            try db.execute("DELETE FROM progress WHERE scope=? AND item=?", [.text(scope), .text(target)])
        }
    }

    func favouriteFlags(_ requests: [WatchProgressRequest]) throws -> [Bool] {
        if requests.isEmpty { return [] }
        let (db,key) = try open()
        var result = Array(repeating:false,count:requests.count)
        for start in stride(from:0,to:requests.count,by:100) {
            let end=min(start+100,requests.count)
            var values:[CatalogValue]=[]
            for index in start..<end {
                let r=requests[index]
                values += [.integer(Int64(index)),.text(try PlaylistIdentity.scope(for:r.connection,key:key)),.text(r.item.kind.rawValue),.text(try identifier(r.item,key:key))]
            }
            let rows=Array(repeating:"(?,?,?,?)",count:end-start).joined(separator:",")
            try db.statement("WITH wanted(slot,scope,kind,item) AS(VALUES \(rows)) SELECT w.slot FROM wanted w JOIN favourites f ON f.scope=w.scope AND f.kind=w.kind AND f.item=w.item") { statement in
                try db.bind(values,to:statement)
                while try db.step(statement) { result[Int(sqlite3_column_int64(statement,0))]=true }
            }
        }
        return result
    }

    func isFavourite(_ channel: Channel, connection: PlaylistConnection) throws -> Bool {
        let (db, key) = try open()
        return try db.scalar("SELECT count(*) FROM favourites WHERE scope=? AND kind=? AND item=?", [
            .text(try PlaylistIdentity.scope(for: connection, key: key)), .text(channel.kind.rawValue),
            .text(try identifier(WatchProgressIdentity(channel), key: key))]) > 0
    }

    func setFavourite(_ enabled: Bool, channel: Channel, connection: PlaylistConnection) throws {
        let (db, key) = try open()
        let scope = try PlaylistIdentity.scope(for: connection, key: key), kind = channel.kind.rawValue
        let item = try identifier(WatchProgressIdentity(channel), key: key)
        try db.transaction {
            if !enabled {
                try db.execute("DELETE FROM favourites WHERE scope=? AND kind=? AND item=?", [.text(scope), .text(kind), .text(item)])
                return
            }
            // Keep provider provenance/URL, omit unneeded large opaque metadata from the durable bookmark.
            let p = channel.provider
            let provider = p.map { ProviderRecord(id: $0.id, categoryIDs: $0.categoryIDs, container: $0.container,
                originalURL: $0.originalURL, order: $0.order, season: $0.season, episode: $0.episode, sourceKey: $0.sourceKey) }
            let compact = Channel(id: channel.id, name: channel.name, group: channel.group, url: channel.url, kind: channel.kind,
                categoryID: channel.categoryID, seriesID: channel.seriesID, artworkURL: channel.artworkURL, provider: provider, categoryIDs: channel.categoryIDs)
            guard let bytes = try AES.GCM.seal(JSONEncoder().encode(compact), using: key,
                authenticating: Data((scope + ":fav:" + item).utf8)).combined else { throw CatalogStoreError.corrupt }
            let rank = try db.scalar("SELECT COALESCE(MAX(rank),-1)+1 FROM favourites WHERE scope=? AND kind=?", [.text(scope), .text(kind)])
            try db.execute("INSERT INTO favourites VALUES(?,?,?,?,?) ON CONFLICT(scope,kind,item) DO UPDATE SET payload=excluded.payload", [.text(scope), .text(kind), .text(item), .integer(Int64(rank)), .blob(bytes)])
        }
    }

    func favourites(connection: PlaylistConnection, kind: ContentKind, offset: Int = 0, limit: Int = 100) throws -> [FavouriteBookmark] {
        let (db, key) = try open()
        let scope = try PlaylistIdentity.scope(for: connection, key: key)
        return try db.statement("SELECT item,payload FROM favourites WHERE scope=? AND kind=? ORDER BY rank,item LIMIT ? OFFSET ?") { statement in
            try db.bind([.text(scope), .text(kind.rawValue), .integer(Int64(max(1,min(limit,101)))), .integer(Int64(max(0,offset)))], to: statement)
            var values: [FavouriteBookmark] = []
            while try db.step(statement) {
                let item = CatalogDatabase.string(statement,0)
                let bytes = try AES.GCM.open(AES.GCM.SealedBox(combined: CatalogDatabase.data(statement,1)), using: key,
                    authenticating: Data((scope + ":fav:" + item).utf8))
                values.append(FavouriteBookmark(id: item, channel: try JSONDecoder().decode(Channel.self,from: bytes)))
            }
            return values
        }
    }

    func moveFavourite(connection: PlaylistConnection, kind: ContentKind, item: String, before: String?) throws {
        let (db,key) = try open()
        let scope = try PlaylistIdentity.scope(for: connection,key:key)
        let bindings: [CatalogValue] = [.text(scope),.text(kind.rawValue)]
        try db.transaction {
            guard try db.scalar("SELECT count(*) FROM favourites WHERE scope=? AND kind=? AND item=?", bindings + [.text(item)]) == 1 else { throw CatalogStoreError.staleSnapshot }
            let old = try db.scalar("SELECT rank FROM favourites WHERE scope=? AND kind=? AND item=?", bindings + [.text(item)])
            var target: Int
            if let before {
                if before == item { return }
                guard try db.scalar("SELECT count(*) FROM favourites WHERE scope=? AND kind=? AND item=?",bindings + [.text(before)]) == 1 else { throw CatalogStoreError.staleSnapshot }
                target = try db.scalar("SELECT rank FROM favourites WHERE scope=? AND kind=? AND item=?",bindings + [.text(before)])
                if old < target { target -= 1 }
            } else { target = try db.scalar("SELECT MAX(rank) FROM favourites WHERE scope=? AND kind=?",bindings) }
            if target < old {
                try db.execute("UPDATE favourites SET rank=rank+1 WHERE scope=? AND kind=? AND rank>=? AND rank<?",bindings + [.integer(Int64(target)),.integer(Int64(old))])
            } else if target > old {
                try db.execute("UPDATE favourites SET rank=rank-1 WHERE scope=? AND kind=? AND rank>? AND rank<=?",bindings + [.integer(Int64(old)),.integer(Int64(target))])
            }
            try db.execute("UPDATE favourites SET rank=? WHERE scope=? AND kind=? AND item=?",[.integer(Int64(target))]+bindings+[.text(item)])
        }
    }

}

struct HistoryTicket: Equatable, Sendable { let account: Int; let item: Int }
struct FavouriteBookmark: Identifiable, Sendable { let id: String; let channel: Channel }
struct RecentBookmark: Identifiable, Sendable { let id: String; let identity: WatchProgressIdentity }
