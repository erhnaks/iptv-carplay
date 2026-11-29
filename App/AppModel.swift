import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    @Published private(set) var connection: PlaylistConnection?
    @Published private(set) var channels: [Channel] = []
    @Published private(set) var categories: [LibraryCategory] = []
    @Published private(set) var selectedKind: ContentKind = .live
    @Published private(set) var loading = false
    @Published private(set) var warningCount = 0
    @Published var errorMessage: String?
    let playback = PlaybackCoordinator()
    private let store = ConnectionStore()
    private let service = PlaylistService()
    private var started = false
    private var requestID = UUID()
    private var task: Task<Void, Never>?
    private var cache: [ContentKind: PlaylistImport] = [:]
    private var m3uCatalog: PlaylistImport?

    func start() {
        guard !started else { return }
        started = true
        do {
            connection = try store.load()
            if let connection { fetch(connection, persist: false) }
        } catch { errorMessage = String(localized: "storage.error") }
    }

    func connect(_ input: String) {
        do { fetch(try PlaylistService.connection(from: input), persist: true, kind: .live) }
        catch { errorMessage = String(localized: "playlist.invalidURL") }
    }

    func connectXtream(server: String, username: String, password: String) {
        do { fetch(try XtreamURLBuilder.connection(server: server, username: username, password: password), persist: true, kind: .live) }
        catch { errorMessage = Self.message(for: error) }
    }

    func selectKind(_ kind: ContentKind) {
        guard selectedKind != kind, let connection else { return }
        cancelImport()
        selectedKind = kind
        channels = []; categories = []; warningCount = 0; errorMessage = nil
        if let snapshot = connection.isXtream ? cache[kind] : m3uCatalog { apply(snapshot, kind: kind) }
        else { fetch(connection, persist: false, kind: kind) }
    }

    func episodes(for series: Channel, connection: PlaylistConnection) async throws -> [Channel] {
        try await service.episodes(series, connection: connection)
    }

    func refresh() {
        if let connection { fetch(connection, persist: false, kind: selectedKind) }
    }

    func cancelImport() {
        requestID = UUID()
        task?.cancel()
        task = nil
        loading = false
    }

    func removeConnection() {
        do { try store.remove() }
        catch { errorMessage = String(localized: "storage.error"); return }
        cancelImport()
        playback.stop()
        connection = nil
        channels = []
        categories = []
        selectedKind = .live
        cache = [:]; m3uCatalog = nil
        warningCount = 0
    }

    private func fetch(_ candidate: PlaylistConnection, persist: Bool, kind: ContentKind = .live) {
        cancelImport()
        let id = UUID()
        requestID = id
        loading = true
        errorMessage = nil
        task = Task { [weak self] in
            guard let self else { return }
            defer { if requestID == id { loading = false; task = nil } }
            do {
                let result = try await service.load(candidate, kind: kind)
                guard !Task.isCancelled, requestID == id else { return }
                if persist { try store.save(candidate) }
                playback.stop()
                if candidate != connection { cache = [:]; m3uCatalog = nil }
                connection = candidate
                selectedKind = kind
                if candidate.isXtream { cache[kind] = result } else { m3uCatalog = result }
                apply(result, kind: kind)
            } catch is CancellationError {
            } catch {
                guard requestID == id else { return }
                errorMessage = Self.message(for: error)
            }
        }
    }

    private func apply(_ snapshot: PlaylistImport, kind: ContentKind) {
        channels = snapshot.channels.filter { $0.kind == kind }
        categories = connection?.isXtream == true ? snapshot.categories : CategoryOrganizer.organize(channels)
        warningCount = snapshot.warningCount
    }

    static func message(for error: Error) -> String {
        let key: String.LocalizationValue
        switch error as? PlaylistError {
        case .invalidURL: key = "playlist.invalidURL"
        case .invalidEncoding: key = "playlist.encoding"
        case .noChannels: key = "playlist.empty"
        case .hlsManifest: key = "playlist.hlsManifest"
        case .network: key = "playlist.network"
        case .missingCredentials: key = "xtream.missingCredentials"
        case .authentication: key = "xtream.authentication"
        case .expired: key = "xtream.expired"
        case .disabled: key = "xtream.disabled"
        case .providerResponse: key = "xtream.invalidResponse"
        case nil: key = "storage.error"
        }
        return String(localized: key)
    }
}
