import CryptoKit
import Foundation
import SQLite3

struct EPGSnapshot: Sendable {
    let generation: String
    let savedAt: Date
    let channels: [XMLTVChannel]
    func isFresh(at now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(savedAt)
        return age >= 0 && age < 6 * 3600
    }
}

struct EPGNowNext: Equatable, Sendable {
    var current: XMLTVProgramme?
    var next: XMLTVProgramme?
}

/// Disposable encrypted guide database. Owned by EPGRepository's actor; never
/// shares transactions or generations with playlists, Keychain or preferences.
final class EPGStore {
    private let database: CatalogDatabase
    private let key: SymmetricKey
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(url: URL, keyData: Data, maximumBytes: Int = 256 * 1024 * 1024) throws {
        guard keyData.count == 32 else { throw CatalogStoreError.corrupt }
        key = SymmetricKey(data: keyData)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var folder = url.deletingLastPathComponent()
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: folder.path)
        #endif
        database = try CatalogDatabase(url: url, maximumBytes: maximumBytes)
        let version = try database.scalar("PRAGMA user_version")
        guard version == 0 || version == 1 else { throw CatalogStoreError.schema }
        if version == 0 {
            try database.transaction {
                try database.execute("CREATE TABLE guides(scope TEXT PRIMARY KEY, generation TEXT NOT NULL UNIQUE, saved_at REAL NOT NULL, payload BLOB NOT NULL)")
                try database.execute("CREATE TABLE programmes(generation TEXT NOT NULL REFERENCES guides(generation) ON DELETE CASCADE, ordinal INTEGER NOT NULL, channel TEXT NOT NULL, start REAL NOT NULL, end REAL NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(generation,ordinal)) WITHOUT ROWID")
                try database.execute("CREATE INDEX programmes_lookup ON programmes(generation,channel,start,end)")
                try database.execute("PRAGMA user_version=1")
            }
        }
    }

    func snapshot(_ connection: PlaylistConnection) throws -> EPGSnapshot? {
        try database.statement("SELECT generation,saved_at,payload FROM guides WHERE scope=?") { statement in
            try database.bind([.text(try scope(connection))], to: statement)
            guard try database.step(statement) else { return nil }
            let generation = CatalogDatabase.string(statement, 0)
            return EPGSnapshot(generation: generation, savedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                channels: try open(CatalogDatabase.data(statement, 2), context: generation))
        }
    }

    func save(_ guide: XMLTVParseResult, connection: PlaylistConnection, at now: Date = Date()) throws -> EPGSnapshot {
        guard guide.isStructurallyValid, !guide.channels.isEmpty, !guide.programmes.isEmpty else { throw EPGError.invalidGuide }
        let generation = UUID().uuidString
        let scope = try scope(connection)
        try database.transaction {
            // Rollback retains the old guide on cancellation, capacity or any write error.
            try database.execute("DELETE FROM guides WHERE scope=?", [.text(scope)])
            try database.execute("INSERT INTO guides VALUES(?,?,?,?)", [.text(scope), .text(generation), .real(now.timeIntervalSince1970),
                .blob(try seal(guide.channels, context: generation))])
            try database.statement("INSERT INTO programmes VALUES(?,?,?,?,?,?)") { statement in
                for (ordinal, programme) in guide.programmes.enumerated() {
                    try database.bind([.text(generation), .integer(Int64(ordinal)), .text(token(programme.channelID)),
                        .real(programme.startsAt.timeIntervalSince1970), .real(programme.endsAt.timeIntervalSince1970),
                        .blob(try seal(programme, context: generation + ":\(ordinal)"))], to: statement)
                    _ = try database.step(statement)
                }
            }
            // The application currently supports one saved connection. Retain at
            // most four disposable scopes, never evict the scope being refreshed.
            try database.execute("DELETE FROM guides WHERE scope IN (SELECT scope FROM guides WHERE scope<>? ORDER BY saved_at DESC LIMIT -1 OFFSET 3)", [.text(scope)])
        }
        return EPGSnapshot(generation: generation, savedAt: now, channels: guide.channels)
    }

    /// One indexed batch for visible rows. Select at most two ordinals per channel
    /// before reading payloads; future days never enter a payload-ranking sort.
    func programmes(_ ids: Set<String>, snapshot: EPGSnapshot, at now: Date) throws -> [String: EPGNowNext] {
        guard !ids.isEmpty else { return [:] }
        let pairs = ids.map { ($0, token($0)) }
        let originals = Dictionary(pairs.map { ($0.1, $0.0) }, uniquingKeysWith: { first, _ in first })
        var result: [String: EPGNowNext] = [:]
        // Bound SQLite parameters even if a future caller requests a large batch.
        for offset in stride(from: 0, to: pairs.count, by: 100) {
            let batch = pairs[offset..<min(offset + 100, pairs.count)]
            let time = CatalogValue.real(now.timeIntervalSince1970)
            try database.statement(Self.programmeQuery(count: batch.count)) { statement in
                try database.bind(batch.map { .text($0.1) } + [.text(snapshot.generation), time, time,
                    .text(snapshot.generation), time, time, .text(snapshot.generation)], to: statement)
                while try database.step(statement) {
                    guard let id = originals[CatalogDatabase.string(statement, 1)] else { continue }
                    let ordinal = sqlite3_column_int64(statement, 0)
                    let programme: XMLTVProgramme = try open(CatalogDatabase.data(statement, 2), context: snapshot.generation + ":\(ordinal)")
                    if programme.startsAt <= now { result[id, default: EPGNowNext()].current = programme }
                    else { result[id, default: EPGNowNext()].next = programme }
                }
            }
        }
        return result
    }

    static func programmeQuery(count: Int) -> String {
        let rows = Array(repeating: "(?)", count: count).joined(separator: ",")
        return """
            WITH wanted(channel) AS (VALUES \(rows)), selected AS (
              SELECT (SELECT ordinal FROM programmes WHERE generation=? AND channel=w.channel
                AND start<=? AND end>? ORDER BY start,ordinal LIMIT 1) AS ordinal FROM wanted w
              UNION ALL
              SELECT (SELECT ordinal FROM programmes WHERE generation=? AND channel=w.channel
                AND start>? AND end>? ORDER BY start,ordinal LIMIT 1) AS ordinal FROM wanted w
            ) SELECT p.ordinal,p.channel,p.payload,p.start FROM selected s
              JOIN programmes p ON p.generation=? AND p.ordinal=s.ordinal
            """
    }

    func remove(_ connection: PlaylistConnection) throws {
        try database.execute("DELETE FROM guides WHERE scope=?", [.text(try scope(connection))])
    }

    private func scope(_ connection: PlaylistConnection) throws -> String { try PlaylistIdentity.scope(for: connection, key: key) }
    private func token(_ id: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(id.utf8), using: key).map { String(format: "%02x", $0) }.joined()
    }
    private func seal<T: Encodable>(_ value: T, context: String) throws -> Data {
        guard let data = try AES.GCM.seal(encoder.encode(value), using: key, authenticating: Data(context.utf8)).combined else { throw CatalogStoreError.corrupt }
        return data
    }
    private func open<T: Decodable>(_ data: Data, context: String) throws -> T {
        try decoder.decode(T.self, from: AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key, authenticating: Data(context.utf8)))
    }
}
