import SwiftUI

struct PosterArtwork: View {
    let channel: Channel
    let connection: PlaylistConnection
    let progress: WatchProgressModel
    var body: some View {
        ArtworkImage(url: channel.artworkURL, symbol: channel.kind.symbol, pixels: 720, connection: connection)
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay(alignment: .bottom) { WatchProgressOverlay(progress: progress, channel: channel, connection: connection) }
            .overlay(alignment: .topTrailing) { FavouriteBadge(progress: progress, channel: channel, connection: connection).padding(5) }
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct PosterCard: View {
    let channel: Channel
    let connection: PlaylistConnection
    let progress: WatchProgressModel
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PosterArtwork(channel: channel, connection: connection, progress: progress)
            Text(verbatim: channel.displayTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                .lineLimit(textSize.isAccessibilitySize ? 3 : 2, reservesSpace: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.contentShape(Rectangle())
    }
}

struct PosterItemLink: View {
    @ObservedObject var model: AppModel
    let channel: Channel
    let connection: PlaylistConnection
    let generation: String
    var removeRecent: (() -> Void)? = nil
    var body: some View {
        NavigationLink {
            MediaDetailView(model: model, channel: channel, connection: connection, generation: generation)
        } label: { PosterCard(channel: channel, connection: connection, progress: model.playback.progress) }
        .buttonStyle(.plain).accessibilityIdentifier("channel-\(channel.id)")
        .modifier(ContentContext(model:model,channel:channel,connection:connection,removeRecent:removeRecent))
    }
}

/// One bounded grid implementation for Show All and scoped title searches.
struct PosterCatalogView: View {
    @ObservedObject var model: AppModel
    let source: LibrarySource
    let connection: PlaylistConnection
    let categoryID: String?
    var query = ""
    @Binding var bookmark: PosterGridBookmark?
    @ScaledMetric(relativeTo: .body) private var cardWidth = 140.0
    @State private var channels: [Channel] = []
    @State private var nextOffset: Int?
    @State private var total = 0
    @State private var loading = true
    @State private var error: String?
    @State private var loaded: Request?
    @State private var paging = false
    @State private var pageTask: Task<Void, Never>?
    @State private var retry = 0
    @State private var windowStart = 0
    @State private var visibleIDs = Set<Int>()
    @State private var viewport = CGRect.zero
    @State private var restoredBookmark: PosterGridBookmark?
    @State private var scrollTarget: Int?
    @State private var restoringScroll = false
    private struct Request: Equatable {
        let generation: String
        let category: String?
        let query: String
        let retry: Int
    }
    private var request: Request { Request(generation: source.generation, category: categoryID, query: query, retry: retry) }

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if !loading {
                        Text(total, format: .number).font(.subheadline).foregroundStyle(.secondary)
                            .accessibilityIdentifier("posterTotal")
                    }
                    if windowStart > 0 {
                        Button("Show previous") { loadMore(previous: true) }.disabled(paging)
                            .accessibilityIdentifier("posterLoadPrevious")
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: min(max(1, geometry.size.width - 32), cardWidth),
                                                         maximum: max(cardWidth, 240)), spacing: 16, alignment: .top)], spacing: 20) {
                        ForEach(channels) { channel in
                            PosterItemLink(model: model, channel: channel, connection: connection, generation: source.generation).id(channel.id)
                                .onAppear { restoreScroll(using: proxy) }
                                .onGeometryChange(for: Bool.self) { geometry in
                                    let row = geometry.frame(in: .global)
                                    return viewport.height > 0 && row.minY <= viewport.midY && row.maxY > viewport.midY
                                } action: { visible in
                                    if visible { visibleIDs.insert(channel.id) }
                                    else { visibleIDs.remove(channel.id) }
                                }
                        }
                    }
                    if loading { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
                    else if let error {
                        Text(verbatim: error).font(.footnote).foregroundStyle(.secondary)
                        Button("Try again") { retry += 1 }
                    } else if channels.isEmpty {
                        if query.isEmpty { ContentUnavailableView("Nothing here yet", systemImage: "film") }
                        else { ContentUnavailableView.search(text: query) }
                    }
                    if nextOffset != nil, !loading {
                        Button("Show more") { loadMore() }.disabled(paging)
                            .frame(maxWidth: .infinity, minHeight: 48).accessibilityIdentifier("posterLoadMore")
                    }
                }.padding(16)
            }.scrollDismissesKeyboard(.interactively)
            .accessibilityElement(children: .contain).accessibilityIdentifier("posterGrid")
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { viewport = $0 }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { restoredBookmark = nil; scrollTarget = nil }
                if phase == .idle { remember() }
            }
            .onChange(of: visibleIDs) { _, _ in
                if let target = scrollTarget, visibleIDs.contains(target) { scrollTarget = nil }
                else { restoreScroll(using: proxy) }
            }
            .onChange(of: scrollTarget) { _, _ in restoreScroll(using: proxy) }
            }
        }
        .background(HarborStyle.canvas)
        .task(id: request) {
            let current = request
            // Navigation back from an episode/detail must retain the installed grid and scroll position.
            guard loaded != current else { return }
            pageTask?.cancel(); paging = false; loading = true; error = nil; channels = []; nextOffset = nil
            do {
                if !query.isEmpty { try await Task.sleep(for: .milliseconds(180)) }
                let saved = bookmark.flatMap { value in
                    value.categoryID == categoryID && value.query == query && value.generation == source.generation ? value : nil
                }
                var offset = max(0, (saved?.pageOffset ?? 0) / 100 * 100)
                var page = try await model.page(source, categoryID: categoryID, query: query, offset: offset)
                if page.channels.isEmpty, offset > 0 {
                    offset = 0; page = try await model.page(source, categoryID: categoryID, query: query)
                }
                guard !Task.isCancelled, current == request else { return }
                restoredBookmark = saved.flatMap { value in page.channels.contains(where: { $0.id == value.anchorID }) ? value : nil }
                scrollTarget = restoredBookmark?.anchorID
                channels = page.channels; total = page.total; nextOffset = page.nextOffset
                windowStart = offset; visibleIDs = []; loaded = current; loading = false
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, current == request else { return }
                self.error = AppModel.message(for: error); loading = false
            }
        }
        .onDisappear { remember(); pageTask?.cancel(); paging = false }
    }

    private func loadMore(previous: Bool = false) {
        guard !paging else { return }
        let offset: Int
        if previous { guard windowStart > 0 else { return }; offset = max(0, windowStart - 100) }
        else { guard let nextOffset else { return }; offset = nextOffset }
        let current = request
        let anchor = channels.first(where: { visibleIDs.contains($0.id) })?.id
        paging = true
        pageTask = Task {
            defer { if current == request { paging = false } }
            do {
                let page = try await model.page(source, categoryID: categoryID, query: query, offset: offset)
                guard !Task.isCancelled, current == request else { return }
                if previous {
                    channels = page.channels + channels; windowStart = offset; scrollTarget = anchor
                } else { channels += page.channels; nextOffset = page.nextOffset }
                total = page.total; error = nil
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, current == request else { return }
                self.error = AppModel.message(for: error)
            }
        }
    }

    private func remember() {
        guard loaded == request else { return }
        if let restoredBookmark { save(restoredBookmark); return }
        guard let index = channels.firstIndex(where: { visibleIDs.contains($0.id) }) else { return }
        save(PosterGridBookmark(categoryID: categoryID, query: query, generation: source.generation,
            anchorID: channels[index].id, pageOffset: (windowStart + index) / 100 * 100))
    }

    private func save(_ value: PosterGridBookmark) {
        bookmark = value
        if let kind = channels.first?.kind {
            // Persist even while the shelf navigation parent is offscreen.
            model.rememberPosterBookmark(value, connection: connection, kind: kind)
        }
    }

    private func restoreScroll(using proxy: ScrollViewProxy) {
        guard let target = scrollTarget, !restoringScroll, channels.contains(where: { $0.id == target }) else { return }
        restoringScroll = true
        let current = request
        DispatchQueue.main.async {
            restoringScroll = false
            guard target == scrollTarget, current == request else { return }
            proxy.scrollTo(target, anchor: .center)
        }
    }
}
