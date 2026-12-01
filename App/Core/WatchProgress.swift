import CryptoKit
import Foundation
import SQLite3

/// Resource identity survives catalogue refresh/reordering. Exact duplicate resources share history;
/// conflicting IDs with different supplied sources/containers remain distinct. No title guessing.
struct WatchProgressIdentity: Codable, Equatable, Sendable {
    let kind: ContentKind
    let isSeries: Bool
    let providerID: String?
    let source: String?
    let container: String?
    let season: String?
    let episode: String?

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
        guard version == 0 || version == 1 else { throw CatalogStoreError.schema }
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
        database = db; self.key = key
        return (db, key)
    }

    private func identifier(_ item: WatchProgressIdentity, parent: WatchProgressIdentity? = nil, key: SymmetricKey) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return HMAC<SHA256>.authenticationCode(for: try encoder.encode([item] + (parent.map { [$0] } ?? [])), using: key)
            .map { String(format: "%02x", $0) }.joined()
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

    func save(_ progress: WatchProgress, for request: WatchProgressRequest) throws {
        guard progress.item == request.item,
              let valid = WatchProgress.recording(position: progress.position, duration: progress.duration, request: request, intentionalSeek: true),
              valid == progress else { throw CatalogStoreError.corrupt }
        let (db, key) = try open()
        let scope = try PlaylistIdentity.scope(for: request.connection, key: key)
        let item = try identifier(request.item, parent: request.series, key: key)
        let payload = try AES.GCM.seal(JSONEncoder().encode(progress), using: key,
                                      authenticating: Data((scope + ":" + item).utf8)).combined
        guard let payload else { throw CatalogStoreError.corrupt }
        try db.transaction {
            try db.execute("INSERT INTO progress(scope,item,payload) VALUES(?,?,?) ON CONFLICT(scope,item) DO UPDATE SET payload=excluded.payload",
                           [.text(scope), .text(item), .blob(payload)])
            if let series = request.series {
                try db.execute("INSERT INTO series(scope,item,target) VALUES(?,?,?) ON CONFLICT(scope,item) DO UPDATE SET target=excluded.target",
                               [.text(scope), .text(try identifier(series, key: key)), .text(item)])
            }
        }
    }
}
