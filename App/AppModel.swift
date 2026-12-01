import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    @Published private(set) var connection: PlaylistConnection?
    @Published private(set) var channelCount = 0
    @Published private(set) var categories: [LibraryCategory] = []
    @Published private(set) var selectedKind: ContentKind = .live
    @Published private(set) var loading = false
    @Published private(set) var importProgress = ImportProgress(stage: .connecting)
    @Published private(set) var startupResolved = false
    @Published private(set) var needsPlaylistSetup = true
    @Published private(set) var warningCount = 0
    @Published private(set) var libraryRevision = 0
    @Published private(set) var connectionRevision = 0
    private(set) var source: LibrarySource?
    @Published var errorMessage: String?
    let playback = PlaybackCoordinator()
    let epg = EPGModel()
    private let store = ConnectionStore()
    private let service = PlaylistService()
    private let repository = LibraryRepository()
    private var browseMemory: [Data: [ContentKind: BrowseState]] = [:]
    private var browseSequence: UInt64 = 0
    private var started = false
    private var requestID = UUID()
    private var task: Task<Void, Never>?
    private var cache: [ContentKind: LibrarySource] = [:]
    private var activeFetch: (connection: PlaylistConnection, kind: ContentKind, persist: Bool)?

    func start() {
        guard !started else { return }
        started = true
        do {
            connection = try store.load()
            needsPlaylistSetup = connection == nil || !UserDefaults.standard.bool(forKey: "playlistSetup.completed")
            if let connection { fetch(connection, persist: false, useCache: true) }
        } catch { errorMessage = String(localized: "The saved connection couldn't be read or updated on this device.") }
        startupResolved = true
    }

    func connect(_ input: String) {
        do { fetch(try PlaylistService.connection(from: input), persist: true, kind: .live) }
        catch { errorMessage = String(localized: "Enter a complete HTTP or HTTPS address.") }
    }

    func connectXtream(server: String, username: String, password: String) {
        do { fetch(try XtreamURLBuilder.connection(server: server, username: username, password: password), persist: true, kind: .live) }
        catch { errorMessage = Self.message(for: error) }
    }

    func connect(_ candidate: PlaylistConnection) {
        fetch(candidate, persist: true, kind: .live)
    }

    /// Name-only edits keep their cache and work offline. Source/account edits
    /// use the existing validated replacement flow before changing Keychain.
    @discardableResult
    func updateConnection(_ candidate: PlaylistConnection) -> Bool {
        guard let current = connection else { connect(candidate); return false }
        do {
            guard try PlaylistIdentity.data(for: current) == PlaylistIdentity.data(for: candidate) else {
                connect(candidate)
                return false
            }
            if current != candidate {
                try store.save(candidate)
                connection = candidate
            }
            errorMessage = nil
            return true
        } catch {
            errorMessage = Self.message(for: error)
            return false
        }
    }

    func selectKind(_ kind: ContentKind) {
        guard selectedKind != kind, let connection else { return }
        cancelImport()
        selectedKind = kind
        channelCount = 0; categories = []; source = nil; libraryRevision += 1; errorMessage = nil
        if let snapshot = cache[kind] {
            apply(snapshot)
            if snapshot.isFresh { return }
        }
        fetch(connection, persist: false, kind: kind, useCache: true)
    }

    func cachedMovieDetail(for movie: Channel, connection: PlaylistConnection, generation: String) async throws -> MovieDetailSnapshot? {
        try await repository.cachedMovieDetail(movie, connection: connection, generation: generation)
    }

    func movieDetail(for movie: Channel, connection: PlaylistConnection, generation: String, refresh: Bool = false) async throws -> MovieDetailSnapshot {
        try await repository.movieDetail(movie, connection: connection, generation: generation, refresh: refresh)
    }

    func episodeSource(for series: Channel, connection: PlaylistConnection, refresh: Bool = false) async throws -> LibrarySource {
        try await repository.episodeSource(series, connection: connection, refresh: refresh)
    }

    func cachedEpisodes(for series: Channel, connection: PlaylistConnection) async throws -> LibrarySource? {
        try await repository.cachedEpisodes(series, connection: connection)
    }

    func resolveFavourites(_ identities: [WatchProgressIdentity], source: LibrarySource) async throws -> [Channel?] {
        try await repository.resolveFavourites(identities,source:source)
    }

    func page(_ source: LibrarySource, categoryID: String? = nil, query: String = "", offset: Int = 0, limit: Int = 100) async throws -> CatalogPage {
        try await repository.page(source, categoryID: categoryID, query: query, offset: offset, limit: limit)
    }

    func shelfPreview(_ source: LibrarySource, category: LibraryCategory?) async throws -> LibraryShelf {
        try await repository.shelfPreview(source, category: category)
    }

    func browseState(connection: PlaylistConnection, kind: ContentKind) async -> BrowseState {
        guard let identity = try? PlaylistIdentity.data(for: connection) else { return BrowseState() }
        if let state = browseMemory[identity]?[kind] { return state }
        let stored = (try? await repository.browseState(connection: connection, kind: kind)) ?? BrowseState()
        if let newer = browseMemory[identity]?[kind] { return newer }
        if !Task.isCancelled, self.connection == connection { browseMemory[identity, default: [:]][kind] = stored }
        return stored
    }

    func rememberBrowseState(_ state: BrowseState, connection: PlaylistConnection, kind: ContentKind) {
        guard self.connection == connection, let identity = try? PlaylistIdentity.data(for: connection) else { return }
        browseMemory[identity, default: [:]][kind] = state
        browseSequence += 1
        let sequence = browseSequence
        Task { try? await repository.saveBrowseState(state, connection: connection, kind: kind, sequence: sequence) }
    }

    func rememberPosterBookmark(_ bookmark: PosterGridBookmark, connection: PlaylistConnection, kind: ContentKind) {
        guard let identity = try? PlaylistIdentity.data(for: connection) else { return }
        var state = browseMemory[identity]?[kind] ?? BrowseState(generation: bookmark.generation)
        state.posterGrid = bookmark
        rememberBrowseState(state, connection: connection, kind: kind)
    }

    func refresh() {
        if let connection { fetch(connection, persist: false, kind: selectedKind) }
    }

    func refreshAndWait() async {
        refresh()
        await task?.value
    }

    func cancelImport() {
        requestID = UUID()
        task?.cancel()
        task = nil
        activeFetch = nil
        loading = false
    }

    func removeConnection() {
        do { try store.remove() }
        catch { errorMessage = String(localized: "The saved connection couldn't be read or updated on this device."); return }
        cancelImport()
        playback.stop()
        if let connection {
            epg.remove(connection)
            if let identity = try? PlaylistIdentity.data(for: connection) { browseMemory[identity] = nil }
            browseSequence += 1
            let sequence = browseSequence
            Task {
                try? await repository.removeBrowseState(connection: connection, sequence: sequence)
                try? await repository.removeCached(connection)
            }
        }
        connection = nil
        channelCount = 0
        categories = []
        selectedKind = .live
        cache = [:]; source = nil; libraryRevision += 1
        warningCount = 0
        needsPlaylistSetup = true
    }

    private func fetch(_ candidate: PlaylistConnection, persist: Bool, kind: ContentKind = .live, useCache: Bool = false) {
        if let activeFetch, loading, activeFetch.connection == candidate, activeFetch.kind == kind, activeFetch.persist == persist { return }
        cancelImport()
        activeFetch = (candidate, kind, persist)
        let id = UUID()
        requestID = id
        loading = true
        importProgress = ImportProgress(stage: .connecting)
        errorMessage = nil
        task = Task { [weak self] in
            guard let self else { return }
            defer { if requestID == id { loading = false; task = nil; activeFetch = nil } }
            do {
                if useCache, let cached = try? await repository.cached(candidate, kind: kind) {
                    guard !Task.isCancelled, requestID == id else { return }
                    cache[kind] = cached
                    apply(cached)
                    if cached.isFresh { importProgress = ImportProgress(stage: .complete); return }
                }
                let result = try await service.load(candidate, kind: kind) { [weak self] update in
                    Task { @MainActor [weak self] in
                        guard let self, self.requestID == id, self.loading,
                              update.stage.rawValue >= self.importProgress.stage.rawValue else { return }
                        if update.stage == self.importProgress.stage,
                           update.receivedBytes < self.importProgress.receivedBytes { return }
                        self.importProgress = update
                    }
                }
                let previousCount = candidate == connection ? (candidate.isXtream
                    ? cache[kind]?.count ?? 0 : cache.values.reduce(0) { $0 + $1.count }) : 0
                try result.validateReplacement(previousCount: previousCount, savingConnection: persist,
                                               replacingSavedConnection: persist && connection != nil)
                guard !Task.isCancelled, requestID == id else { return }
                importProgress = ImportProgress(stage: .saving)
                let saved = try await repository.save(result, connection: candidate, kind: kind,
                    savingConnection: persist, replacingSavedConnection: persist && connection != nil,
                    preservingConnection: connection)
                guard !Task.isCancelled, requestID == id else { return }
                if persist {
                    try store.save(candidate)
                    UserDefaults.standard.set(true, forKey: "playlistSetup.completed")
                    connectionRevision += 1
                }
                // Browsing cached content can start playback before a stale refresh finishes.
                if !useCache || candidate != connection { playback.stop(reason: "catalogLoaded") }
                if candidate != connection || !candidate.isXtream { cache = [:] }
                connection = candidate
                selectedKind = kind
                cache[kind] = saved.source
                warningCount = result.warningCount
                apply(saved.source)
                if !saved.persisted { errorMessage = String(localized: "Your library couldn't be saved on this device. You can keep browsing, but reopening may need an internet connection.") }
                importProgress = ImportProgress(stage: .complete)
                if persist { needsPlaylistSetup = false }
            } catch is CancellationError {
            } catch {
                guard requestID == id else { return }
                errorMessage = Self.message(for: error)
            }
        }
    }

    private func apply(_ snapshot: LibrarySource) {
        source = snapshot
        if selectedKind == .live, let connection { epg.configure(connection, headers: snapshot.headerAttributes) }
        channelCount = snapshot.count
        categories = snapshot.categories
        warningCount = snapshot.warningCount
        libraryRevision += 1
    }

    static func message(for error: Error) -> String {
        let key: String.LocalizationValue
        switch error as? PlaylistError {
        case .invalidURL: key = "Enter a complete HTTP or HTTPS address."
        case .invalidEncoding: key = "Use a playlist encoded as UTF-8."
        case .noChannels: key = "No playable channel entries were found. Check that this is an extended M3U playlist."
        case .hlsManifest: key = "This is a single HLS stream. Add an M3U channel playlist instead."
        case .network: key = "The playlist couldn't be downloaded. Check the address, connection, and provider access, then try again."
        case .missingCredentials: key = "Enter your Xtream username and password, or paste a provider get.php URL containing both."
        case .authentication: key = "Access was rejected. Check your address, username, password, and provider permissions."
        case .expired: key = "Your provider reports that this account has expired."
        case .disabled: key = "Your provider reports that this account is disabled or inactive."
        case .providerResponse: key = "The provider returned an unsupported response. Check the server address and try again."
        case nil: key = "The saved connection couldn't be read or updated on this device."
        }
        return String(localized: key)
    }
}
