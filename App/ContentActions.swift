import SwiftUI

/// Small shared membership marker; visible-item reads use the existing batched store path.
struct FavouriteBadge: View {
    @ObservedObject var progress: WatchProgressModel
    let channel: Channel
    let connection: PlaylistConnection?
    @State private var favourite = false
    @State private var installedRequest: WatchProgressRequest?
    private struct Load: Equatable {
        let request: WatchProgressRequest?
        let revision: UInt64
    }
    private var request: WatchProgressRequest? {
        connection.map { WatchProgressRequest(channel: channel, connection: $0) }
    }
    private var visible: Bool { favourite && request != nil && installedRequest == request }
    var body: some View {
        Image(systemName: "star.fill").font(.system(size: 10, weight: .semibold))
        .foregroundStyle(Color.accentColor).frame(width: 18, height: 18)
        .background(.regularMaterial, in: Circle()).opacity(visible ? 1 : 0)
        .accessibilityLabel("Favourites").accessibilityIdentifier("favouriteBadge-\(channel.id)")
        .accessibilityHidden(!visible)
        .allowsHitTesting(false)
        .task(id: Load(request: request, revision: progress.favouritesRevision)) {
            guard let connection, let request else { favourite = false; installedRequest = nil; return }
            let value = await progress.favourite(channel, connection: connection)
            guard !Task.isCancelled, request == self.request else { return }
            favourite = value; installedRequest = request
        }
    }
}

struct CategoryCollections {
    let recentCount: Int
    let favouriteCount: Int
    let open: (LibraryCollection) -> Void
}

/// User collections precede provider categories without becoming provider category IDs.
struct LibraryCategorySelector: View {
    @ObservedObject var model: AppModel
    let kind: ContentKind
    let source: LibrarySource?
    let connection: PlaylistConnection?
    @Binding var selected: String?
    let openCollection: (LibraryCollection) -> Void
    @ObservedObject private var progress: WatchProgressModel
    @State private var recentCount = 0
    @State private var favouriteCount = 0
    @State private var loadedConnection: PlaylistConnection?
    private struct Request: Equatable {
        let connection: PlaylistConnection?
        let kind: ContentKind
        let favourites: UInt64
        let recents: UInt64
    }
    private var request: Request {
        Request(connection: connection, kind: kind, favourites: progress.favouritesRevision, recents: progress.recentsRevision)
    }
    private var collections: CategoryCollections? {
        guard source != nil, let connection, loadedConnection == connection,
              model.connection == connection, model.selectedKind == kind else { return nil }
        return CategoryCollections(recentCount: recentCount, favouriteCount: favouriteCount, open: openCollection)
    }
    init(model: AppModel, kind: ContentKind, source: LibrarySource?, connection: PlaylistConnection?, selected: Binding<String?>,
         openCollection: @escaping (LibraryCollection) -> Void) {
        self.model = model; self.kind = kind; self.source = source; self.connection = connection; _selected = selected
        self.openCollection = openCollection
        progress = model.playback.progress
    }
    var body: some View {
        CategorySelector(categories: source?.categories ?? [], total: source?.count ?? 0,
                         revision: model.libraryRevision, selected: $selected, collections: collections)
            .task(id: request) {
                let current = request
                guard let connection else { return }
                do {
                    let counts = try await progress.collectionCounts(connection: connection, kind: kind)
                    guard !Task.isCancelled, current == request, model.connection == connection else { return }
                    recentCount = counts.recent; favouriteCount = counts.favourites; loadedConnection = connection
                } catch {
                    progress.libraryError = String(localized: "Library changes couldn't be saved. Try again.")
                }
            }
    }
}

/// One action set for native context menus and visible row/detail menus.
@MainActor
private final class ContentActionState: ObservableObject {
    @Published var favourite: Bool?
    @Published var history: WatchProgress?
    @Published var request: WatchProgressRequest?
    func load(channel: Channel, connection: PlaylistConnection, series: Channel?, progress: WatchProgressModel) async {
        let request=WatchProgressRequest(channel:channel,connection:connection,series:series)
        async let flag=progress.favourite(channel,connection:connection)
        async let saved=progress.load(request)
        let values=await (flag,saved)
        guard !Task.isCancelled else { return }
        favourite=values.0; history=values.1; self.request=request
    }
}

private struct ContentActionItems: View {
    let model: AppModel
    let channel: Channel
    let connection: PlaylistConnection
    let series: Channel?
    @ObservedObject var data: ContentActionState
    var removeRecent: (() -> Void)? = nil
    var body: some View {
        let progress=model.playback.progress
        let request=WatchProgressRequest(channel:channel,connection:connection,series:series)
        let favourite = data.request == request ? data.favourite : nil
        let hasProgress = data.request == request && (data.history?.position ?? 0) > 0
        if series == nil {
            Button(favourite == true ? "Remove favourite" : "Add favourite",systemImage:favourite == true ? "star.slash" : "star") {
                guard model.connection?.url == connection.url, model.connection?.xtream == connection.xtream,
                      let favourite=favourite else { return }
                Task { await progress.setFavourite(!favourite,channel:channel,connection:connection) }
            }.disabled(favourite == nil).accessibilityIdentifier("toggleFavourite")
        }
        if channel.kind != .live, let url=channel.url {
            Button(hasProgress ? "Play from beginning" : "Play",systemImage:"play.fill") {
                guard model.connection?.url == connection.url, model.connection?.xtream == connection.xtream else { return }
                model.playback.play(url:url,title:channel.displayTitle,progress:request,fromBeginning:hasProgress)
            }.accessibilityIdentifier(hasProgress ? "playFromBeginning" : "playContent")
        }
        if data.request == request, data.history != nil || removeRecent != nil {
            Button(channel.seriesID == nil ? "Remove watch history" : "Remove last episode history",systemImage:"clock.badge.xmark",role:.destructive) {
                guard model.connection?.url == connection.url, model.connection?.xtream == connection.xtream else { return }
                if let removeRecent { removeRecent() }
                else { Task { await progress.removeHistory(request,connection:connection) } }
            }.accessibilityIdentifier("removeWatchHistory")
        }
    }
}

private struct ContentActionLoad: Equatable {
    let request: WatchProgressRequest
    let favourites: UInt64
    let history: UInt64
}

struct ContentActions: View {
    let model: AppModel
    let channel: Channel
    let connection: PlaylistConnection
    var series: Channel? = nil
    @ObservedObject private var progress: WatchProgressModel
    @StateObject private var data=ContentActionState()
    init(model: AppModel, channel: Channel, connection: PlaylistConnection, series: Channel? = nil) {
        self.model=model; self.channel=channel; self.connection=connection; self.series=series
        progress=model.playback.progress
    }
    var body: some View {
        Menu {
            ContentActionItems(model:model,channel:channel,connection:connection,series:series,data:data)
        } label: {
            Image(systemName:"ellipsis.circle").frame(minWidth:44,minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.borderless).accessibilityLabel("Content actions")
        .task(id:ContentActionLoad(request:WatchProgressRequest(channel:channel,connection:connection,series:series),favourites:progress.favouritesRevision,history:progress.revision)) {
            await data.load(channel:channel,connection:connection,series:series,progress:progress)
        }
    }
}

struct ContentContext: ViewModifier {
    let model: AppModel
    let channel: Channel
    let connection: PlaylistConnection
    var series: Channel? = nil
    @ObservedObject private var progress: WatchProgressModel
    @StateObject private var data=ContentActionState()
    private let removeRecentAction: (() -> Void)?
    init(model: AppModel,channel: Channel,connection: PlaylistConnection,series: Channel? = nil, removeRecent: (() -> Void)? = nil) {
        self.model=model;self.channel=channel;self.connection=connection;self.series=series
        removeRecentAction = removeRecent
        progress=model.playback.progress
    }
    func body(content: Content) -> some View {
        content.contextMenu {
            ContentActionItems(model:model,channel:channel,connection:connection,series:series,data:data,removeRecent:removeRecentAction)
        }
        .task(id:ContentActionLoad(request:WatchProgressRequest(channel:channel,connection:connection,series:series),favourites:progress.favouritesRevision,history:progress.revision)) {
            await data.load(channel:channel,connection:connection,series:series,progress:progress)
        }
    }
}

struct OptionalContentContext: ViewModifier {
    let model: AppModel
    let channel: Channel
    let connection: PlaylistConnection?
    func body(content: Content) -> some View {
        if let connection { content.modifier(ContentContext(model:model,channel:channel,connection:connection)) }
        else { content }
    }
}

struct FavouriteDestinationLink: View {
    let model: AppModel
    let connection: PlaylistConnection
    let kind: ContentKind
    let source: LibrarySource
    var body: some View {
        NavigationLink {
            LibraryCollectionView(model:model,connection:connection,kind:kind,source:source)
        } label: { Label("Favourites",systemImage:"star") }
        .accessibilityIdentifier("openFavourites")
    }
}

enum LibraryCollection: Hashable { case favourites, recent }

private struct CollectionBookmark: Identifiable {
    let id: String
    let identity: WatchProgressIdentity
    var favourite: FavouriteBookmark?
    var recent: RecentBookmark?
}

/// Favourites retain manual order; recent playback uses the same paged destination in visit order.
struct LibraryCollectionView: View {
    @ObservedObject var model: AppModel
    let connection: PlaylistConnection
    let kind: ContentKind
    let source: LibrarySource
    let collection: LibraryCollection
    @ObservedObject private var progress: WatchProgressModel
    @State private var bookmarks: [CollectionBookmark] = []
    @State private var resolved: [String: Channel] = [:]
    @State private var resolvedGeneration: String?
    private var currentSource: LibrarySource {
        if model.connection?.url == connection.url, model.connection?.xtream == connection.xtream,
           model.selectedKind == kind, let current=model.source { return current }
        return source
    }
    @State private var next: CollectionBookmark?
    @State private var loading = true
    @State private var failed = false
    @State private var retry = 0
    @Environment(\.dismiss) private var dismiss
    @State private var loadedWindowLimit = 0
    private var accountActive: Bool { model.connection?.url == connection.url && model.connection?.xtream == connection.xtream }
    @State private var windowLimit = 100
    @State private var loadEpoch = UUID()
    @State private var loadedRevision: UInt64?
    @State private var loadedSourceGeneration: String?
    @State private var editMode: EditMode = .inactive
    @ScaledMetric(relativeTo: .body) private var cardWidth = 140.0
    private var revision: UInt64 { collection == .favourites ? progress.favouritesRevision : progress.recentsRevision }

    init(model: AppModel, connection: PlaylistConnection, kind: ContentKind, source: LibrarySource, collection: LibraryCollection = .favourites) {
        self.model=model; self.connection=connection; self.kind=kind; self.source=source; self.collection=collection
        progress=model.playback.progress
    }
    var body: some View {
        Group {
            if kind == .live || editMode.isEditing { list }
            else { posterGrid }
        }
        .background(Color(uiColor: .systemBackground))
        .navigationTitle(collection == .favourites ? "Favourites" : "Recently watched")
        .disabled(!accountActive)
        .onChange(of:model.connection) { _, _ in if !accountActive { dismiss() } }
        .toolbar { if collection == .favourites { EditButton().disabled(loading || bookmarks.isEmpty) } }
        .environment(\.editMode, $editMode)
        .task(id: "\(revision)-\(currentSource.generation)-\(windowLimit)-\(retry)") { await load() }
    }
    private var list: some View {
        List {
            ForEach(bookmarks) { bookmark in
                HStack {
                    if let channel = resolved[bookmark.id], resolvedGeneration == currentSource.generation {
                        Group {
                        if kind == .live {
                            Button {
                                if let url=channel.url { model.playback.play(url:url,title:channel.displayTitle,
                                    progress:WatchProgressRequest(channel:channel,connection:connection)) }
                            } label: {
                                LibraryRow(channel: channel, connection: connection, epg: model.epg, progress: progress)
                            }.buttonStyle(.plain).disabled(channel.url == nil)
                                .accessibilityIdentifier("\(collection == .favourites ? "favourite" : "recent")-\(channel.id)")
                        } else {
                            NavigationLink {
                                MediaDetailView(model:model,channel:channel,connection:connection,generation:currentSource.generation)
                            } label: {
                                HStack(spacing: 14) {
                                    PosterArtwork(channel: channel, connection: connection, progress: progress)
                                        .frame(width: 64, height: 96)
                                    Text(verbatim: channel.displayTitle).font(.body.weight(.medium)).foregroundStyle(.primary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }.padding(.vertical, 5)
                            }.accessibilityIdentifier("\(collection == .favourites ? "favourite" : "recent")-\(channel.id)")
                        }
                        }.modifier(ContentContext(model:model,channel:channel,connection:connection))
                        if kind != .live {
                            ContentActions(model:model,channel:channel,connection:connection).accessibilityIdentifier("favouriteActions-\(channel.id)")
                        }
                    } else {
                        unavailableItem(bookmark)
                    }
                }
                .moveDisabled(collection != .favourites)
                .swipeActions {
                    if collection == .recent {
                        Button("Remove watch history", systemImage: "clock.badge.xmark", role: .destructive) { remove(bookmark) }
                    }
                }
            }
            .onMove { offsets, destination in
                guard collection == .favourites, offsets.count == 1, let index=offsets.first else { return }
                let moving=bookmarks[index]
                var reordered=bookmarks
                reordered.move(fromOffsets:offsets,toOffset:destination)
                guard let location=reordered.firstIndex(where:{$0.id == moving.id}) else { return }
                let before = location+1 < reordered.count ? reordered[location+1].id : next?.id
                bookmarks=reordered
                Task {
                    if !(await progress.moveFavourite(connection:connection,kind:kind,item:moving.id,before:before)) { retry += 1 }
                }
            }
            status
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(Color(uiColor: .systemBackground))
    }
    private var posterGrid: some View {
        GeometryReader { geometry in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: min(max(1, geometry.size.width - 32), cardWidth),
                                                         maximum: max(cardWidth, 240)), spacing: 16, alignment: .top)], spacing: 20) {
                        ForEach(bookmarks) { bookmark in
                            if let channel = resolved[bookmark.id], resolvedGeneration == currentSource.generation {
                                PosterItemLink(model: model, channel: channel, connection: connection, generation: currentSource.generation,
                                               removeRecent: collection == .recent ? { remove(bookmark) } : nil)
                                    .accessibilityIdentifier("\(collection == .favourites ? "favourite" : "recent")-\(channel.id)")
                            } else {
                                VStack(alignment: .leading, spacing: 8) {
                                    ArtworkImage(url: nil, symbol: kind.symbol, pixels: 720, connection: connection)
                                        .aspectRatio(2.0 / 3.0, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
                                    unavailableItem(bookmark)
                                }
                            }
                        }
                    }
                    status
                }.padding(16)
            }
        }
    }
    private func unavailableItem(_ bookmark: CollectionBookmark) -> some View {
        HStack {
            VStack(alignment: .leading) {
                if let favourite = bookmark.favourite {
                    Text(verbatim: MediaMetadata.safeText(favourite.channel.name, connection: connection) ?? String(localized: "Untitled item"))
                }
                if loading || resolvedGeneration != currentSource.generation { ProgressView() }
                else { Text("Unavailable in current library").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Button(collection == .favourites ? "Remove favourite" : "Remove watch history",
                   systemImage: collection == .favourites ? "star.slash" : "clock.badge.xmark") { remove(bookmark) }
                .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
        }
    }
    @ViewBuilder private var status: some View {
        if loading { ProgressView() }
        if failed { Button("Try again") { retry += 1 } }
        if !loading && !failed && bookmarks.isEmpty {
            Text(collection == .favourites ? "No favourites yet" : "No recently watched items yet").foregroundStyle(.secondary)
        }
        if next != nil { Button("Show more") { windowLimit += 100 }.disabled(loading).frame(minHeight: 44) }
    }
    private func remove(_ bookmark: CollectionBookmark) {
        guard accountActive else { return }
        Task {
            if let favourite = bookmark.favourite {
                await progress.setFavourite(false, channel: favourite.channel, connection: connection)
            } else if let recent = bookmark.recent {
                await progress.removeRecent(recent, connection: connection, kind: kind)
            }
        }
    }
    private func load() async {
        guard accountActive else { return }
        let activeSource=currentSource
        let epoch=UUID(); loadEpoch=epoch
        let currentRevision=revision
        let extending=loadedRevision == currentRevision && loadedSourceGeneration == activeSource.generation && !failed && windowLimit > loadedWindowLimit
        loading=true; failed=false
        defer { if loadEpoch == epoch { loading=false } }
        do {
            // SQL hydration remains bounded, including while extending the native reorder list.
            var entries:[CollectionBookmark]=extending ? bookmarks : []
            var offset=entries.count
            var following=extending ? next : nil
            let previousCount=entries.count
            while offset < windowLimit {
                let page: [CollectionBookmark]
                if collection == .favourites {
                    page = try await progress.favourites(connection:connection,kind:kind,offset:offset).map {
                        CollectionBookmark(id: $0.id, identity: WatchProgressIdentity($0.channel), favourite: $0)
                    }
                } else {
                    page = try await progress.recents(connection:connection,kind:kind,offset:offset).map {
                        CollectionBookmark(id: $0.id, identity: $0.identity, recent: $0)
                    }
                }
                try Task.checkCancellation()
                entries += page.prefix(100)
                if page.count <= 100 { following=nil; break }
                following=page.last; offset += 100
            }
            var current:[String:Channel]=extending ? resolved : [:]
            for start in stride(from:previousCount,to:entries.count,by:100) {
                let batch=Array(entries[start..<min(start+100,entries.count)])
                let values=try await model.resolveFavourites(batch.map(\.identity),source:activeSource)
                for (entry,value) in zip(batch,values) { if let value { current[entry.id]=value } }
            }
            try Task.checkCancellation()
            guard accountActive, loadEpoch == epoch, currentRevision == revision,
                  activeSource.generation == currentSource.generation else { return }
            bookmarks=entries; resolved=current; resolvedGeneration=activeSource.generation
            next=following; loadedWindowLimit=windowLimit
            loadedSourceGeneration=activeSource.generation; loadedRevision=currentRevision
        } catch is CancellationError {} catch { if loadEpoch == epoch { failed=true } }
    }
}

struct HistorySettingsSection: View {
    @ObservedObject var progress: WatchProgressModel
    let connection: PlaylistConnection
    @State private var clearing = false
    var body: some View {
        Section {
            Button("Clear watch history", systemImage: "clock.badge.xmark", role: .destructive) { clearing = true }
                .accessibilityIdentifier("clearWatchHistory")
        } header: { Text("Watch history") }
        .alert("Clear watch history for this playlist?", isPresented: $clearing) {
            Button("Clear watch history", role: .destructive) {
                Task { await progress.removeHistory(nil, connection: connection) }
            }.accessibilityIdentifier("confirmClearWatchHistory")
            Button("Cancel", role: .cancel) {}
        } message: { Text("Favourites, connections and library content will be kept.") }
    }
}
