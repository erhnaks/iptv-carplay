import SwiftUI

/// Visible artwork requests coalesce into bounded SQL batches. No full-history cache or per-poster query.
@MainActor
final class WatchProgressModel: ObservableObject {
    @Published private(set) var favouritesRevision: UInt64 = 0
    @Published private(set) var recentsRevision: UInt64 = 0
    @Published var libraryError: String?
    @Published private(set) var revision: UInt64 = 0
    @Published private(set) var unavailable = false
    private let store = WatchProgressStore()
    private var pending: [(WatchProgressRequest, CheckedContinuation<WatchProgress?, Never>)] = []
    private var favouriteReads: [(WatchProgressRequest, CheckedContinuation<Bool,Never>)] = []
    private var favouriteReadTask: Task<Void,Never>?
    private var readTask: Task<Void, Never>?
    private var writeTail: Task<Void, Never>?
    private var recentTail: Task<Void, Never>?
    private var pendingWrites: [(WatchProgress, WatchProgressRequest, HistoryTicket)] = []

    func load(_ request: WatchProgressRequest) async -> WatchProgress? {
        await withCheckedContinuation { continuation in
            pending.append((request, continuation))
            guard readTask == nil else { return }
            readTask = Task {
                try? await Task.sleep(for: .milliseconds(10))
                let batch = pending
                pending.removeAll(); readTask = nil
                // A close/reopen must see the latest submitted checkpoint, even before its disk write finishes.
                await writeTail?.value
                do {
                    let values = try await store.load(batch.map(\.0))
                    for (entry, value) in zip(batch, values) { entry.1.resume(returning: value) }
                } catch {
                    unavailable = true
                    for entry in batch { entry.1.resume(returning: nil) }
                }
            }
        }
    }

    func beginPlayback(_ request: WatchProgressRequest) async throws -> (WatchProgress?, HistoryTicket) {
        await writeTail?.value
        do { return try await store.beginHistory(request) }
        catch { unavailable = true; throw error }
    }

    func removeHistory(_ request: WatchProgressRequest?, connection: PlaylistConnection) async {
        do {
            try await store.removeHistory(request, connection: connection)
            unavailable=false
            revision &+= 1
            recentsRevision &+= 1
        } catch { libraryError = String(localized: "Library changes couldn't be saved. Try again.") }
    }

    func favourite(_ channel: Channel, connection: PlaylistConnection) async -> Bool {
        await withCheckedContinuation { continuation in
            favouriteReads.append((WatchProgressRequest(channel:channel,connection:connection),continuation))
            guard favouriteReadTask == nil else { return }
            favouriteReadTask=Task {
                try? await Task.sleep(for:.milliseconds(10))
                let batch=favouriteReads; favouriteReads=[]; favouriteReadTask=nil
                do {
                    let flags=try await store.favouriteFlags(batch.map(\.0))
                    for (entry,flag) in zip(batch,flags) { entry.1.resume(returning:flag) }
                } catch {
                    libraryError=String(localized:"Library changes couldn't be saved. Try again.")
                    for entry in batch { entry.1.resume(returning:false) }
                }
            }
        }
    }

    func setFavourite(_ enabled: Bool, channel: Channel, connection: PlaylistConnection) async {
        do { try await store.setFavourite(enabled,channel:channel,connection:connection); favouritesRevision &+= 1 }
        catch { libraryError = String(localized: "Library changes couldn't be saved. Try again.") }
    }

    func favourites(connection: PlaylistConnection, kind: ContentKind, offset: Int) async throws -> [FavouriteBookmark] {
        try await store.favourites(connection:connection,kind:kind,offset:offset,limit:101)
    }

    func recordRecent(_ request: WatchProgressRequest, ticket: HistoryTicket) {
        let previous = recentTail
        recentTail = Task {
            await previous?.value
            do {
                if try await store.recordRecent(request, ticket: ticket) { recentsRevision &+= 1 }
            } catch { libraryError = String(localized: "Library changes couldn't be saved. Try again.") }
        }
    }

    func recents(connection: PlaylistConnection, kind: ContentKind, offset: Int) async throws -> [RecentBookmark] {
        await recentTail?.value
        return try await store.recents(connection: connection, kind: kind, offset: offset, limit: 101)
    }

    func collectionCounts(connection: PlaylistConnection, kind: ContentKind) async throws -> (recent: Int, favourites: Int) {
        await recentTail?.value
        return try await store.collectionCounts(connection: connection, kind: kind)
    }

    func removeRecent(_ bookmark: RecentBookmark, connection: PlaylistConnection, kind: ContentKind) async {
        do {
            try await store.removeRecent(bookmark, connection: connection, kind: kind)
            revision &+= 1; recentsRevision &+= 1
        } catch { libraryError = String(localized: "Library changes couldn't be saved. Try again.") }
    }

    func moveFavourite(connection: PlaylistConnection, kind: ContentKind, item: String, before: String?) async -> Bool {
        do {
            try await store.moveFavourite(connection:connection,kind:kind,item:item,before:before)
            favouritesRevision &+= 1
            return true
        } catch {
            libraryError = String(localized: "Library changes couldn't be saved. Try again.")
            return false
        }
    }

    func save(_ value: WatchProgress, request: WatchProgressRequest, ticket: HistoryTicket) {
        if let index = pendingWrites.firstIndex(where: { $0.1.connection == request.connection && $0.1.item == request.item && $0.1.series == request.series }) {
            pendingWrites[index] = (value, request, ticket)
        } else { pendingWrites.append((value, request, ticket)) }
        guard writeTail == nil else { return }
        let background = UIApplication.shared.beginBackgroundTask(withName: "Save watch progress") { [weak self] in
            Task { @MainActor in self?.writeTail?.cancel() }
        }
        writeTail = Task {
            defer {
                writeTail = nil
                if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
            }
            while !pendingWrites.isEmpty, !Task.isCancelled {
                let (value, request, ticket) = pendingWrites.removeFirst()
                do {
                    guard try await store.save(value, for: request, ticket: ticket) else { continue }
                    unavailable = false
                    revision &+= 1
                } catch { unavailable = true }
            }
        }
    }

}

/// Same minimal bottom-edge treatment for shelf/grid posters, detail heroes and episode thumbnails.
struct WatchProgressOverlay: View {
    @ObservedObject var progress: WatchProgressModel
    let channel: Channel
    let connection: PlaylistConnection
    var series: Channel? = nil
    @State private var value: WatchProgress?
    @State private var installedRequest: WatchProgressRequest?

    private struct Load: Equatable { let revision: UInt64; let request: WatchProgressRequest }
    private var request: WatchProgressRequest { WatchProgressRequest(channel: channel, connection: connection, series: series) }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let value, installedRequest == request {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(.black.opacity(0.55))
                        Rectangle().fill(Color.accentColor).frame(width: geometry.size.width * value.fraction)
                    }
                }
                .frame(height: 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(channel.seriesID == nil ? String(localized: "Watch progress") : String(localized: "Episode progress"))
                .accessibilityValue(Text(value.fraction, format: .percent.precision(.fractionLength(0))))
                .accessibilityIdentifier("watchProgress-\(channel.id)")
                if value.completed {
                    Image(systemName: "checkmark.circle.fill").font(.caption.weight(.semibold))
                        .foregroundStyle(.white).padding(5).background(.black.opacity(0.65), in: Capsule())
                        .padding(6).frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityLabel(channel.seriesID == nil ? String(localized: "Watched") : String(localized: "Episode watched"))
                        .accessibilityIdentifier("watched-\(channel.id)")
                }
            }
        }
        .allowsHitTesting(false)
        .task(id: Load(revision: progress.revision, request: request)) {
            let loaded = await progress.load(request)
            guard !Task.isCancelled, !(loaded == nil && progress.unavailable) else { return }
            value = loaded
            installedRequest = request
        }
    }
}
