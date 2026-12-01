import SwiftUI

struct DetailEpisode: Identifiable, Sendable {
    let channel: Channel
    let metadata: MediaMetadata
    let season: String?
    let number: String?
    let startsSeason: Bool
    var id: Int { channel.id }
}

/// Screen-local state; repository owns networking, persistence and request reuse.
@MainActor
final class MediaDetailState: ObservableObject {
    @Published private(set) var metadata = MediaMetadata()
    @Published private(set) var episodes: [DetailEpisode] = []
    @Published private(set) var restoringResume = false
    @Published private(set) var resumeEpisode: DetailEpisode?
    @Published private(set) var loading = true
    @Published private(set) var paging = false
    @Published private(set) var error: String?
    @Published private(set) var nextOffset: Int?
    private var source: LibrarySource?
    private var loaded = false
    private var epoch = UUID()
    private var resumeRevision: UInt64 = 0
    private var pageTask: Task<Void, Never>?
    let channel: Channel
    let connection: PlaylistConnection
    let generation: String

    init(channel: Channel, connection: PlaylistConnection, generation: String) {
        self.channel = channel; self.connection = connection; self.generation = generation
    }

    func load(model: AppModel, refresh: Bool = false) async {
        guard !loaded || refresh else { return }
        pageTask?.cancel(); paging = false
        let current = UUID(); epoch = current
        loading = true; error = nil
        do {
            if !loaded {
                let initial = await map(nil)
                try Task.checkCancellation()
                guard current == epoch else { return }
                metadata = initial
            }
            try Task.checkCancellation()
            if channel.seriesID != nil {
                if !refresh, let cached = try? await model.cachedEpisodes(for: channel, connection: connection) {
                    try await showEpisodes(cached, model: model, epoch: current)
                    guard current == epoch else { return }
                    loading = false; loaded = true
                    if cached.isFresh { return }
                }
                let value = try await model.episodeSource(for: channel, connection: connection, refresh: refresh)
                try await showEpisodes(value, model: model, epoch: current)
            } else if connection.isXtream, channel.kind == .movie, channel.provider?.id != nil {
                if !refresh, let cached = try? await model.cachedMovieDetail(for: channel, connection: connection, generation: generation) {
                    let value = await map(cached.metadata)
                    try Task.checkCancellation()
                    guard current == epoch else { return }
                    metadata = value; loading = false; loaded = true
                    if cached.isFresh() { return }
                }
                let detail = try await model.movieDetail(for: channel, connection: connection, generation: generation, refresh: refresh)
                let value = await map(detail.metadata)
                try Task.checkCancellation()
                guard current == epoch else { return }
                metadata = value
            }
            guard !Task.isCancelled, current == epoch else { return }
            loading = false; loaded = true
        } catch {
            guard !Task.isCancelled, current == epoch else { return }
            // Failure never clears visible metadata or previously loaded episodes.
            self.error = String(localized: "Details couldn't be refreshed. Your saved information is still available.")
            loading = false
        }
    }

    private func map(_ data: Data?) async -> MediaMetadata {
        let channel = channel, connection = connection
        return await Task.detached(priority: .userInitiated) {
            MediaMetadata.resolve(channel: channel, detail: data, connection: connection)
        }.value
    }

    private func showEpisodes(_ value: LibrarySource, model: AppModel, epoch current: UUID) async throws {
        let page = try await model.page(value)
        let metadata = await map(value.detailMetadata)
        let rows = await Self.present(page.channels, connection: connection, previousSeason: nil)
        try Task.checkCancellation()
        guard current == epoch else { return }
        source = value; self.metadata = metadata; episodes = rows; nextOffset = page.nextOffset; resumeEpisode = nil
        await restoreResume(model: model)
    }

    /// Try the previous positional page first. Reordering falls back to bounded pages;
    /// every candidate is verified by resource identity before using its current provider URL.
    func restoreResume(model: AppModel) async {
        guard channel.seriesID != nil, let source else { return }
        let current = epoch
        resumeRevision &+= 1
        let revision = resumeRevision
        restoringResume = true
        defer { if revision == resumeRevision { restoringResume = false } }
        let saved = await model.playback.progress.load(WatchProgressRequest(channel: channel, connection: connection))
        guard !Task.isCancelled, current == epoch, revision == resumeRevision else { return }
        guard let saved else {
            if !model.playback.progress.unavailable { resumeEpisode = nil }
            return
        }
        if let resumeEpisode, WatchProgressIdentity(resumeEpisode.channel) == saved.item { return }
        if let episode = episodes.first(where: { $0.channel.url != nil && WatchProgressIdentity($0.channel) == saved.item }) {
            resumeEpisode = episode; return
        }
        do {
            let hint = max(0, saved.ordinal / 100 * 100)
            let hinted = try await model.page(source, offset: hint)
            var match = hinted.channels.first { $0.url != nil && WatchProgressIdentity($0) == saved.item }
            var offset = 0
            while match == nil, offset < source.count {
                try Task.checkCancellation()
                guard current == epoch, revision == resumeRevision else { return }
                if offset != hint {
                    let page = try await model.page(source, offset: offset)
                    match = page.channels.first { $0.url != nil && WatchProgressIdentity($0) == saved.item }
                }
                offset += 100
            }
            let rows = await Self.present(match.map { [$0] } ?? [], connection: connection, previousSeason: nil)
            guard !Task.isCancelled, current == epoch, revision == resumeRevision else { return }
            resumeEpisode = rows.first
        } catch {
            // Keep a previously resolved current-provider target on transient read failure.
        }
    }

    func loadMore(model: AppModel) {
        guard !paging, let source, let offset = nextOffset else { return }
        let current = epoch, previous = episodes.last?.season
        paging = true
        pageTask = Task {
            defer { if current == epoch { paging = false } }
            do {
                let page = try await model.page(source, offset: offset)
                let rows = await Self.present(page.channels, connection: connection, previousSeason: previous)
                guard !Task.isCancelled, current == epoch else { return }
                episodes += rows; nextOffset = page.nextOffset; error = nil
            } catch {
                guard !Task.isCancelled, current == epoch else { return }
                self.error = String(localized: "More episodes couldn't be loaded. Try again.")
            }
        }
    }

    func cancelPaging() { pageTask?.cancel(); paging = false }

    private static func present(_ channels: [Channel], connection: PlaylistConnection, previousSeason: String?) async -> [DetailEpisode] {
        await Task.detached(priority: .userInitiated) {
            var previous = previousSeason
            return channels.map { channel in
                let season = MediaMetadata.safeText(channel.provider?.season, connection: connection)
                defer { previous = season }
                return DetailEpisode(channel: channel, metadata: MediaMetadata.resolve(channel: channel, connection: connection),
                    season: season, number: MediaMetadata.safeText(channel.provider?.episode, connection: connection),
                    startsSeason: season != nil && previous != season)
            }
        }.value
    }
}
