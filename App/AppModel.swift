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
    @Published private(set) var libraryRevision = 0
    @Published private(set) var connectionRevision = 0
    private(set) var section: LibrarySection?
    @Published var errorMessage: String?
    let playback = PlaybackCoordinator()
    private let store = ConnectionStore()
    private let service = PlaylistService()
    private var started = false
    private var requestID = UUID()
    private var task: Task<Void, Never>?
    private var cache: [ContentKind: LibrarySection] = [:]
    private var m3uCatalog: [ContentKind: LibrarySection] = [:]

    func start() {
        guard !started else { return }
        started = true
        do {
            connection = try store.load()
            if let connection { fetch(connection, persist: false) }
        } catch { errorMessage = String(localized: "The saved connection couldn't be read or updated on this device.") }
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

    func selectKind(_ kind: ContentKind) {
        guard selectedKind != kind, let connection else { return }
        cancelImport()
        selectedKind = kind
        channels = []; categories = []; section = nil; libraryRevision += 1; errorMessage = nil
        if let snapshot = connection.isXtream ? cache[kind] : m3uCatalog[kind] { apply(snapshot) }
        else { fetch(connection, persist: false, kind: kind) }
    }

    func episodes(for series: Channel, connection: PlaylistConnection) async throws -> [Channel] {
        try await service.episodes(series, connection: connection)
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
        loading = false
    }

    func removeConnection() {
        #if DEBUG
        DebugBridgeSource.clear()
        #endif
        do { try store.remove() }
        catch { errorMessage = String(localized: "The saved connection couldn't be read or updated on this device."); return }
        cancelImport()
        playback.stop()
        connection = nil
        channels = []
        categories = []
        selectedKind = .live
        cache = [:]; m3uCatalog = [:]; section = nil; libraryRevision += 1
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
                let preparation = Task.detached(priority: .userInitiated) {
                    try LibraryCatalog.prepare(result, xtream: candidate.isXtream)
                }
                let prepared = try await withTaskCancellationHandler {
                    try await preparation.value
                } onCancel: { preparation.cancel() }
                guard !Task.isCancelled, requestID == id else { return }
                if persist { try store.save(candidate); connectionRevision += 1 }
                playback.stop(reason: "catalogLoaded")
                if candidate != connection { cache = [:]; m3uCatalog = [:] }
                connection = candidate
                selectedKind = kind
                if candidate.isXtream { cache[kind] = prepared[kind] } else { m3uCatalog = prepared }
                warningCount = result.warningCount
                if let section = prepared[kind] { apply(section) }
            } catch is CancellationError {
            } catch {
                guard requestID == id else { return }
                errorMessage = Self.message(for: error)
            }
        }
    }

    private func apply(_ snapshot: LibrarySection) {
        section = snapshot
        channels = snapshot.channels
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
