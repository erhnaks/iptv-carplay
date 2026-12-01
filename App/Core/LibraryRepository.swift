import Foundation

/// Owns cache policy and episode request reuse, independently of provider networking and UI state.
actor LibraryRepository {
    private var persistentStore: CatalogStore?
    private var browsingStore: BrowseStateStore?
    private struct EpisodeFlight {
        let id: UUID
        let task: Task<LibrarySource, Error>
        var waiters: Set<UUID>
    }
    private var episodeFlights: [Data: EpisodeFlight] = [:]
    var movieFlights: [Data: MovieDetailFlight] = [:]
    let movieLoader: @Sendable (Channel, PlaylistConnection) async throws -> Data
    private let episodeLoader: @Sendable (Channel, PlaylistConnection) async throws -> PlaylistImport

    init(catalogStore: CatalogStore? = nil,
         episodeLoader: @escaping @Sendable (Channel, PlaylistConnection) async throws -> PlaylistImport = {
             try await XtreamService().episodeSnapshot($0, connection: $1)
         }, movieLoader: @escaping @Sendable (Channel, PlaylistConnection) async throws -> Data = {
             try await XtreamService().movieDetail($0, connection: $1)
         }) {
        persistentStore = catalogStore
        self.episodeLoader = episodeLoader
        self.movieLoader = movieLoader
    }

    func catalogStore() throws -> CatalogStore {
        if let persistentStore { return persistentStore }
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let store = try CatalogStore(url: base.appendingPathComponent("ProviderCache/catalog-v1.sqlite"), keyData: CatalogKey.loadOrCreate())
        persistentStore = store
        return store
    }

    private func browseStore() throws -> BrowseStateStore {
        if let browsingStore { return browsingStore }
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let store = try BrowseStateStore(directory: base.appendingPathComponent("BrowsingState"), keyData: CatalogKey.loadOrCreate())
        browsingStore = store
        return store
    }

    func browseState(connection: PlaylistConnection, kind: ContentKind) async throws -> BrowseState {
        try await browseStore().load(connection: connection, kind: kind)
    }

    func saveBrowseState(_ state: BrowseState, connection: PlaylistConnection, kind: ContentKind, sequence: UInt64) async throws {
        try await browseStore().save(state, connection: connection, kind: kind, sequence: sequence)
    }

    func removeBrowseState(connection: PlaylistConnection, sequence: UInt64) async throws {
        try await browseStore().remove(connection: connection, sequence: sequence)
    }

    func cached(_ connection: PlaylistConnection, kind: ContentKind) async throws -> LibrarySource? {
        guard let snapshot = try await catalogStore().snapshot(connection: connection, kind: kind) else { return nil }
        // Validate the initial page before presenting a cached catalogue.
        _ = try await catalogStore().page(snapshot)
        return .stored(snapshot)
    }

    func save(_ result: PlaylistImport, connection: PlaylistConnection, kind: ContentKind,
              savingConnection: Bool, replacingSavedConnection: Bool,
              preservingConnection: PlaylistConnection? = nil) async throws -> (source: LibrarySource, persisted: Bool) {
        do {
            let snapshot = try await catalogStore().save(result, connection: connection, kind: kind,
                savingConnection: savingConnection, replacingSavedConnection: replacingSavedConnection,
                preservingConnection: preservingConnection)
            return (.stored(snapshot), true)
        } catch is CancellationError { throw CancellationError() }
        catch let error as PlaylistError { throw error }
        catch {
            // A full/unavailable cache must not prevent valid provider content from being used.
            // The caller reports the storage failure; SQLite retains its last committed snapshot.
            let sections = try LibraryCatalog.prepare(result, xtream: connection.isXtream)
            guard let section = sections[kind] else { throw CatalogStoreError.corrupt }
            return (.memory(section), false)
        }
    }

    func resolveFavourites(_ identities: [WatchProgressIdentity], source: LibrarySource) async throws -> [Channel?] {
        switch source {
        case .stored(let snapshot): return try await catalogStore().resolve(identities,snapshot:snapshot)
        case .memory(let section):
            let wanted=Set(identities)
            var matches:[WatchProgressIdentity:Channel]=[:]
            for (index,channel) in section.channels.enumerated() {
                if index.isMultiple(of:128) { try Task.checkCancellation() }
                let identity=WatchProgressIdentity(channel)
                if wanted.contains(identity), matches[identity] == nil { matches[identity]=channel }
                if matches.count == wanted.count { break }
            }
            return identities.map { matches[$0] }
        }
    }

    func page(_ source: LibrarySource, categoryID: String? = nil, query: String = "", offset: Int = 0, limit: Int = 100) async throws -> CatalogPage {
        switch source {
        case .stored(let snapshot): return try await catalogStore().page(snapshot, categoryID: categoryID, query: query, offset: offset, limit: limit)
        case .memory(let section):
            let values = try section.matching(categoryID: categoryID, query: query)
            let start = min(max(0, offset), values.count)
            let end = min(start + max(1, min(500, limit)), values.count)
            return CatalogPage(channels: Array(values[start..<end]), total: values.count, nextOffset: end < values.count ? end : nil)
        }
    }

    func removeCached(_ connection: PlaylistConnection) async throws {
        let prefix = try PlaylistIdentity.data(for: connection)
        for request in Array(episodeFlights.keys) where request.starts(with: prefix) {
            episodeFlights.removeValue(forKey: request)?.task.cancel()
        }
        for request in Array(movieFlights.keys) where request.starts(with: prefix) {
            movieFlights.removeValue(forKey: request)?.task.cancel()
        }
        try await catalogStore().remove(connection: connection)
    }
    func cachedEpisodes(_ series: Channel, connection: PlaylistConnection) async throws -> LibrarySource? {
        guard let seriesID = series.seriesID else { return nil }
        let store = try catalogStore()
        let scope = try await store.scope(for: connection)
        let kind = await store.episodeKind(seriesID: seriesID)
        guard let snapshot = try await store.snapshot(scope: scope, kind: kind) else { return nil }
        _ = try await store.page(snapshot)
        return .stored(snapshot)
    }

    func episodeSource(_ series: Channel, connection: PlaylistConnection, refresh: Bool = false) async throws -> LibrarySource {
        guard let seriesID = series.seriesID else { throw PlaylistError.providerResponse }
        let store = try? catalogStore()
        let scope = try await store?.scope(for: connection)
        let kind = await store?.episodeKind(seriesID: seriesID)
        let cached: CatalogSnapshot?
        if let store, let scope, let kind { cached = try? await store.snapshot(scope: scope, kind: kind) }
        else { cached = nil }
        if let cached, let store, !refresh, cached.isFresh() {
            do {
                _ = try await store.page(cached)
                return .stored(cached)
            } catch is CancellationError { throw CancellationError() }
            catch { /* A corrupt cached page must not prevent a provider retry. */ }
        }

        var request = try PlaylistIdentity.data(for: connection)
        request.append(Data(seriesID.utf8))
        let waiter = UUID()
        let flight: EpisodeFlight
        if var existing = episodeFlights[request] {
            existing.waiters.insert(waiter)
            episodeFlights[request] = existing
            flight = existing
        } else {
            flight = EpisodeFlight(id: UUID(), task: Task {
                let result = try await episodeLoader(series, connection)
                try Task.checkCancellation()
                try result.validateReplacement(previousCount: cached?.count ?? 0, savingConnection: false)
                if cached?.detailMetadata != nil && !result.complete { throw PlaylistError.providerResponse }
                if let store, let scope, result.complete {
                    do { return .stored(try await store.saveEpisodes(result, scope: scope, seriesID: seriesID)) }
                    catch is CancellationError { throw CancellationError() }
                    catch let error as PlaylistError { throw error }
                    catch { /* Keep the valid network result usable if local storage is unavailable. */ }
                }
                return .memory(try LibrarySection(channels: result.channels, categories: [], warningCount: result.warningCount, detailMetadata: result.detailMetadata))
            }, waiters: [waiter])
            episodeFlights[request] = flight
        }
        let requestKey = request
        defer { releaseEpisode(requestKey, id: flight.id, waiter: waiter) }
        return try await withTaskCancellationHandler {
            let source = try await flight.task.value
            try Task.checkCancellation()
            return source
        } onCancel: {
            Task { await self.releaseEpisode(requestKey, id: flight.id, waiter: waiter) }
        }
    }

    private func releaseEpisode(_ request: Data, id: UUID, waiter: UUID) {
        guard var flight = episodeFlights[request], flight.id == id else { return }
        flight.waiters.remove(waiter)
        if flight.waiters.isEmpty { flight.task.cancel(); episodeFlights[request] = nil }
        else { episodeFlights[request] = flight }
    }

}
