import Foundation

actor EPGRepository {
    private var persistentStore: EPGStore?
    private let loader: @Sendable (URL) async throws -> XMLTVParseResult
    private var flights: [Data: (id: UUID, task: Task<EPGSnapshot, Error>)] = [:]
    private var cachedSnapshot: (identity: Data, value: EPGSnapshot)?
    private var indexes: [String: EPGChannelMatcher.Index] = [:]

    init(store: EPGStore? = nil, loader: @escaping @Sendable (URL) async throws -> XMLTVParseResult = { try await EPGDownload.load($0) }) {
        persistentStore = store
        self.loader = loader
    }

    private func store() throws -> EPGStore {
        if let persistentStore { return persistentStore }
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let value = try EPGStore(url: base.appendingPathComponent("EPGCache/guide-v1.sqlite"), keyData: CatalogKey.loadOrCreate())
        persistentStore = value
        return value
    }

    func cached(_ connection: PlaylistConnection) throws -> EPGSnapshot? {
        let identity = try PlaylistIdentity.data(for: connection)
        if let cachedSnapshot, cachedSnapshot.identity == identity { return cachedSnapshot.value }
        let snapshot = try store().snapshot(connection)
        cachedSnapshot = snapshot.map { (identity, $0) }
        return snapshot
    }

    func refresh(_ connection: PlaylistConnection, url: URL) async throws -> EPGSnapshot {
        let identity = try PlaylistIdentity.data(for: connection)
        if let flight = flights[identity] { return try await flight.task.value }
        let id = UUID()
        let loader = self.loader
        let task = Task {
            let guide = try await loader(url)
            try Task.checkCancellation()
            return try self.store().save(guide, connection: connection)
        }
        flights[identity] = (id, task)
        defer { if flights[identity]?.id == id { flights[identity] = nil } }
        let snapshot = try await task.value
        guard flights[identity]?.id == id, !Task.isCancelled else { throw CancellationError() }
        cachedSnapshot = (identity, snapshot)
        return snapshot
    }

    func cancel(_ connection: PlaylistConnection) throws {
        let identity = try PlaylistIdentity.data(for: connection)
        flights.removeValue(forKey: identity)?.task.cancel()
    }

    func remove(_ connection: PlaylistConnection) throws {
        try cancel(connection)
        try store().remove(connection)
        indexes = [:]
        cachedSnapshot = nil
    }

    func programmes(for channels: [Channel], connection: PlaylistConnection, at now: Date = Date()) throws -> [Int: EPGNowNext] {
        guard let snapshot = try cached(connection) else { return [:] }
        let index: EPGChannelMatcher.Index
        if let cached = indexes[snapshot.generation] { index = cached }
        else {
            index = EPGChannelMatcher.Index(channels: snapshot.channels.map(\.epgChannel))
            indexes = [snapshot.generation: index]
        }
        var matches: [Int: String] = [:]
        for channel in channels where channel.kind == .live {
            let candidate = EPGSource.candidate(channel, xtream: connection.isXtream)
            if case .matched(let match) = index.match(candidate: candidate, policy: .bulkImport) {
                matches[channel.id] = match.channel.id
            }
        }
        let guide = try store().programmes(Set(matches.values), snapshot: snapshot, at: now)
        return matches.reduce(into: [:]) { result, pair in result[pair.key] = guide[pair.value] }
    }
}
