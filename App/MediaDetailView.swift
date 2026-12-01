import SwiftUI

/// Shared movie/series detail destination. The presenting shelf/grid remains mounted.
struct MediaDetailView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var progress: WatchProgressModel
    @StateObject private var state: MediaDetailState
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSize
    @State private var retry = 0

    init(model: AppModel, channel: Channel, connection: PlaylistConnection, generation: String) {
        self.model = model
        progress = model.playback.progress
        _state = StateObject(wrappedValue: MediaDetailState(channel: channel, connection: connection, generation: generation))
    }

    private var title: String {
        state.metadata.title ?? String(localized: "Untitled item")
    }

    private var playTarget: (channel: Channel, title: String)? {
        if state.channel.seriesID != nil {
            guard let first = state.resumeEpisode ?? state.episodes.first(where: { $0.channel.url != nil }) else { return nil }
            return (first.channel, first.metadata.title ?? String(localized: "Untitled item"))
        }
        return state.channel.url == nil ? nil : (state.channel, title)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                hero
                VStack(alignment: .leading, spacing: 20) {
                    if let target = playTarget, let url = target.channel.url {
                        Button {
                            model.playback.play(url: url, title: target.title, progress: request(for: target.channel))
                        } label: {
                            Label("Play", systemImage: "play.fill").font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .disabled(state.restoringResume)
                        .accessibilityIdentifier("detailPlay")
                        if state.channel.seriesID != nil {
                            Text(verbatim: target.title).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if progress.unavailable {
                        Text("Watch progress couldn't be saved or loaded on this device.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if state.loading { ProgressView("Loading details…").accessibilityIdentifier("detailLoading") }
                    if let error = state.error {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: error).font(.footnote).foregroundStyle(.secondary)
                            Button("Try again") { retry += 1 }
                        }.accessibilityIdentifier("detailRefreshError")
                    }
                    information
                    if state.channel.seriesID != nil { episodeHeading }
                }.padding(.horizontal, 20)
                if state.channel.seriesID != nil { episodeRows }
            }
            .frame(maxWidth: 1040).frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
        .background(HarborStyle.canvas)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ContentActions(model:model,channel:state.channel,connection:state.connection).accessibilityIdentifier("detailContentActions")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Refresh details", systemImage: "arrow.clockwise") { retry += 1 }
                    .disabled(state.loading).accessibilityIdentifier("refreshDetails")
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .accessibilityIdentifier("mediaDetail")
        .refreshable { await state.load(model: model, refresh: true) }
        .task(id: retry) { await state.load(model: model, refresh: retry > 0) }
        .task(id: progress.revision) { await state.restoreResume(model: model) }
        .onDisappear { state.cancelPaging() }
    }

    private func request(for channel: Channel) -> WatchProgressRequest {
        WatchProgressRequest(channel: channel, connection: state.connection,
                             series: state.channel.seriesID == nil ? nil : state.channel)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 120)
            Text(verbatim: title).font(.largeTitle.bold()).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true).padding(20)
                .padding(.bottom, textSize.isAccessibilitySize ? 48 : 24)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("detailTitle")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: textSize.isAccessibilitySize ? 460 : verticalSize == .compact ? 260 : sizeClass == .regular ? 440 : 340)
        .background {
            let backdrops = state.metadata.backdrops, posters = state.metadata.posters
            ArtworkImage(url: backdrops.first ?? posters.first, symbol: state.channel.kind.symbol, pixels: 1600, connection: state.connection,
                         fills: !backdrops.isEmpty,
                         fallbackURLs: Array(backdrops.dropFirst()) + (backdrops.isEmpty ? Array(posters.dropFirst()) : posters),
                         fillingFallbackCount: max(0, backdrops.count - 1))
            LinearGradient(colors: [.clear, .black.opacity(0.2), .black.opacity(0.88)], startPoint: .top, endPoint: .bottom)
        }
        .overlay(alignment: .bottom) { WatchProgressOverlay(progress: progress, channel: state.channel, connection: state.connection) }
        .clipped().accessibilityIdentifier("detailHero")
    }

    @ViewBuilder
    private var information: some View {
        if let original = state.metadata.originalTitle, original != title {
            Text(verbatim: original).font(.title3).foregroundStyle(.secondary).textSelection(.enabled)
        }
        if state.metadata.plot != nil || !state.metadata.fields.isEmpty {
            DetailMetadataView(fields: state.metadata.fields, overview: state.metadata.plot)
                .accessibilityIdentifier("detailMetadata")
        }
    }

    private var episodeHeading: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Episodes").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            // Supplied season titles/numbers only, including explicit empty seasons and season zero.
            if !state.metadata.seasons.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 16) {
                        ForEach(Array(state.metadata.seasons.enumerated()), id: \.offset) { _, season in
                            if let name = season.name { Text(verbatim: name).font(.subheadline) }
                            else if let number = season.number { Text("Season \(number)").font(.subheadline) }
                        }
                    }
                }.scrollIndicators(.hidden)
            }
            if !state.loading, state.episodes.isEmpty {
                Text("No episodes available").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var episodeRows: some View {
        ForEach(state.episodes) { episode in
            if episode.startsSeason, let season = episode.season {
                Text("Season \(season)").font(.headline).accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 20)
            }
            HStack(alignment:.top) {
            DetailEpisodeRow(episode: episode, connection: state.connection, series: state.channel, progress: progress) {
                guard let url = episode.channel.url else { return }
                model.playback.play(url: url, title: episode.metadata.title ?? String(localized: "Untitled item"), progress: request(for: episode.channel))
            }
            .modifier(ContentContext(model:model,channel:episode.channel,connection:state.connection,series:state.channel))
            ContentActions(model:model,channel:episode.channel,connection:state.connection,series:state.channel)
            }.padding(.horizontal,20)
        }
        if state.nextOffset != nil {
            Button("Show more") { state.loadMore(model: model) }
                .disabled(state.paging).frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("episodeLoadMore").padding(.horizontal, 20)
        }
    }
}

private struct DetailEpisodeRow: View {
    let episode: DetailEpisode
    let connection: PlaylistConnection
    let series: Channel
    let progress: WatchProgressModel
    let play: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        Button(action: play) {
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
            layout {
                ArtworkImage(url: episode.metadata.posters.first, symbol: "play.rectangle", pixels: 640, connection: connection,
                             fallbackURLs: Array(episode.metadata.posters.dropFirst()))
                    .frame(width: textSize.isAccessibilitySize ? 240 : 128, height: textSize.isAccessibilitySize ? 135 : 72)
                    .overlay(alignment: .bottom) {
                        WatchProgressOverlay(progress: progress, channel: episode.channel, connection: connection, series: series)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: episode.metadata.title ?? String(localized: "Untitled item"))
                        .font(.headline).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                    if let number = episode.number { Text("Episode \(number)").font(.subheadline).foregroundStyle(.secondary) }
                    if let duration = episode.metadata.fields.first(where: { $0.label == "Duration" }) {
                        Text(verbatim: duration.value).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let plot = episode.metadata.plot {
                        Text(verbatim: plot).font(.subheadline).foregroundStyle(.secondary).lineLimit(textSize.isAccessibilitySize ? nil : 4)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                if episode.channel.url != nil { Image(systemName: "play.fill").foregroundStyle(Color.accentColor) }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(episode.channel.url == nil)
        .accessibilityIdentifier("episode-\(episode.id)")
    }
}
