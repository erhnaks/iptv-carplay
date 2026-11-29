import SwiftUI

extension ContentKind {
    var title: String {
        switch self {
        case .live: String(localized: "Live TV")
        case .movie: String(localized: "Movies")
        case .series: String(localized: "Series")
        }
    }
    var symbol: String {
        switch self {
        case .live: "play.tv"
        case .movie: "film"
        case .series: "rectangle.stack"
        }
    }
}

enum HarborStyle {
    static let accent = Color.blue
    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
}

extension Channel {
    var displayTitle: String { name.isEmpty ? String(localized: "Untitled item") : name }
}

private enum AppAppearance: String, CaseIterable {
    case system, light, dark
    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

private enum LibraryTab: String, CaseIterable {
    case live, movie, series, settings
    var kind: ContentKind? { ContentKind(rawValue: rawValue) }
    var title: String { kind?.title ?? String(localized: "Settings") }
    var symbol: String { kind?.symbol ?? "gearshape" }
}

struct LibraryView: View {
    @ObservedObject var model: AppModel
    @State private var tab = LibraryTab.live
    @State private var adding = false
    @State private var diagnostics = false
    @AppStorage("settings.appearance") private var appearance = AppAppearance.system
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if !model.startupResolved {
                ProgressView()
            } else if model.needsPlaylistSetup || model.connection == nil {
                AddPlaylistView(model: model, canCancel: false)
            } else {
                TabView(selection: $tab) {
                    ForEach(LibraryTab.allCases, id: \.self) { item in
                        Tab(item.title, systemImage: item.symbol, value: item) {
                            NavigationStack {
                                if item == .settings {
                                    SettingsView(model: model, adding: $adding, diagnostics: $diagnostics)
                                } else if item == tab, let kind = item.kind {
                                    LibraryBrowser(model: model, kind: kind)
                                }
                            }
                        }
                    }
                }
                .tabViewStyle(.sidebarAdaptable)
                .onChange(of: tab) { _, value in
                    if let kind = value.kind { model.selectKind(kind) }
                }
            }
        }
        .tint(HarborStyle.accent)
        .preferredColorScheme(appearance.colorScheme)
        .sheet(isPresented: $adding) { AddPlaylistView(model: model) }
        .sheet(isPresented: $diagnostics) { DiagnosticsView(playback: model.playback) }
        .alert("Couldn't continue", isPresented: Binding(get: { model.errorMessage != nil && !adding && !model.needsPlaylistSetup }, set: { if !$0 && !adding { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: { Text(verbatim: model.errorMessage ?? "") }
        .onChange(of: model.connection) { _, _ in tab = .live }
        .onChange(of: model.connectionRevision) { _, _ in tab = .live }
        .modifier(PlayerPresentation(playback: model.playback))
        .onChange(of: phase) { _, value in
            if value == .background { model.playback.phoneBackgrounded() }
        }
    }
}

private struct BrowseRequest: Equatable {
    let revision: Int
    let kind: ContentKind
    let category: String?
    let search: String
}

private struct LibraryBrowser: View {
    @ObservedObject var model: AppModel
    let kind: ContentKind
    @State private var categoryID: String?
    @State private var search = ""
    @State private var choosingCategory = false
    @State private var categoryTitle = String(localized: "All categories")
    @State private var matches: [Channel] = []
    @State private var nextOffset: Int?
    @State private var total = 0
    @State private var pageTask: Task<Void, Never>?
    @State private var paging = false
    @State private var filtering = true
    @State private var restored = false
    @State private var restoration: BrowseState?
    @State private var loadedRequest: BrowseRequest?
    @State private var loadedConnection: PlaylistConnection?
    @State private var loadedGeneration: String?
    @State private var windowStart = 0
    @State private var visibleIDs = Set<Int>()
    @State private var viewport = CGRect.zero
    @State private var bookmarkTask: Task<Void, Never>?
    @State private var lastAnchor: Int?
    @State private var scrollTarget: ScrollTarget?
    @State private var restoredBookmark: BrowseState?
    @State private var restoringScroll = false

    private struct ScrollTarget: Equatable {
        let id: Int
        let revision = UUID()
    }

    private var request: BrowseRequest {
        BrowseRequest(revision: model.libraryRevision, kind: kind, category: categoryID, search: search)
    }

    var body: some View {
        ScrollViewReader { proxy in
        List {
            Section {
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        Label(model.connection?.playlistName ?? "", systemImage: "link")
                            .lineLimit(1).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Text(model.connection?.isXtream == true ? "Xtream" : "M3U")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(HarborStyle.canvas, in: Capsule())
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text("Ready when you are.").font(.title2.bold())
                        Spacer()
                        Text(total, format: .number).monospacedDigit().font(.subheadline).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 6)
            }.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 0))

            if model.loading {
                Section { HStack(spacing: 12) { ProgressView(); Text("Loading playlist…"); Spacer(); Button("Cancel") { model.cancelImport() } } }
            }
            if !filtering && !matches.isEmpty {
                Section {
                    if windowStart > 0 {
                        Button("Show previous") { loadMore(previous: true) }
                            .disabled(paging).accessibilityIdentifier("loadPrevious")
                    }
                    ForEach(matches) { channel in
                        Group {
                        if channel.seriesID != nil, let connection = model.connection {
                            NavigationLink {
                                SeriesView(model: model, series: channel, connection: connection)
                            } label: { LibraryRow(channel: channel) }
                                .accessibilityIdentifier("channel-\(channel.id)")
                        } else {
                            Button {
                                guard let url = channel.url else { return }
                                model.playback.play(url: url, title: channel.displayTitle, using: .vlc)
                            } label: { LibraryRow(channel: channel) }
                                .buttonStyle(.plain).disabled(channel.url == nil)
                                .accessibilityIdentifier("channel-\(channel.id)")
                        }
                        }
                        .id(channel.id)
                        .onAppear {
                            if scrollTarget?.id == channel.id { scrollTarget = nil }
                            else { restoreScroll(using: proxy) }
                        }
                        .onGeometryChange(for: Bool.self) { geometry in
                            let row = geometry.frame(in: .global)
                            return viewport.height > 0 && row.minY <= viewport.midY && row.maxY > viewport.midY
                        } action: { visible in
                            if visible { visibleIDs.insert(channel.id) }
                            else { visibleIDs.remove(channel.id) }
                        }
                    }
                    if nextOffset != nil {
                        Button("Show more") { loadMore() }
                            .disabled(paging)
                            .frame(maxWidth: .infinity, minHeight: 44).accessibilityIdentifier("loadMore")
                    }
                } header: { Text(verbatim: categoryTitle) }
            } else if !model.loading {
                Section {
                    if filtering { ProgressView().frame(maxWidth: .infinity, minHeight: 140) }
                    else if !search.isEmpty { ContentUnavailableView.search(text: search) }
                    else {
                        ContentUnavailableView {
                            Label("Nothing here yet", systemImage: kind.symbol)
                        } description: { Text("Choose another category or section, or reload your source.") }
                        actions: {
                            if categoryID != nil { Button("All categories") { categoryID = nil } }
                            else { Button("Reload playlist") { model.refresh() } }
                        }
                    }
                }.listRowBackground(Color.clear)
            }
            if model.warningCount > 0 {
                Section { Text("\(model.warningCount) import issues found. Some entries or metadata were skipped. Custom playback directives are ignored; some streams may not play.").font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { viewport = $0 }
        .listStyle(.insetGrouped).scrollContentBackground(.hidden).background(HarborStyle.canvas)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Spacer(minLength: 0)
                CategorySelectorButton(title: categoryTitle) { choosingCategory = true }
                    .frame(maxWidth: 420)
            }.padding(.horizontal, 16).padding(.vertical, 8).background(.regularMaterial)
        }
        .navigationTitle(kind.title)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search titles or categories")
        .refreshable { await model.refreshAndWait() }
        .sheet(isPresented: $choosingCategory) {
            CategorySelector(categories: model.categories, total: model.channelCount, revision: model.libraryRevision,
                             selected: Binding(get: { categoryID }, set: { value in
                remember()
                categoryID = value
                categoryTitle = value.flatMap { id in model.categories.first { $0.id == id }?.name }
                    ?? String(localized: value == nil ? "All categories" : "Uncategorized")
                restoration = BrowseState(categoryID: value, query: search, generation: model.source?.generation)
            }))
        }
        .task(id: request) {
            let current = request
            pageTask?.cancel(); paging = false
            filtering = true
            do {
                if !current.search.isEmpty { try await Task.sleep(for: .milliseconds(180)) }
                // A departing tab still owns its rows/bookmark until onDisappear.
                // A newer tab's loading revision must not erase that state.
                guard model.selectedKind == kind, let source = model.source, let connection = model.connection else {
                    filtering = false; return
                }
                if !restored {
                    let saved = await model.browseState(connection: connection, kind: kind)
                    guard !Task.isCancelled, current == request else { return }
                    let state = saved.reconciled(categories: source.categories, generation: source.generation)
                    restoration = state; restored = true
                    categoryID = state.categoryID; search = state.query
                    if current != request { return }
                }
                if let categoryID, !source.categories.contains(where: { $0.id == categoryID }) {
                    self.categoryID = nil
                    restoration = BrowseState(query: search, generation: source.generation)
                    return
                }
                if let loadedGeneration, loadedGeneration != source.generation {
                    restoration = BrowseState(categoryID: categoryID, query: search, generation: source.generation)
                }
                if loadedRequest == current, loadedGeneration == source.generation, !matches.isEmpty {
                    filtering = false; return
                }
                categoryTitle = categoryID.flatMap { id in source.categories.first { $0.id == id }?.name }
                    ?? String(localized: categoryID == nil ? "All categories" : "Uncategorized")
                var offset = restoration?.pageOffset ?? 0
                var values = try await model.page(source, categoryID: current.category, query: current.search, offset: offset)
                if values.channels.isEmpty, offset > 0 {
                    offset = 0
                    values = try await model.page(source, categoryID: current.category, query: current.search)
                }
                guard !Task.isCancelled, current == request else { return }
                let anchor = restoration?.anchorID
                restoredBookmark = anchor.flatMap { id in values.channels.contains(where: { $0.id == id }) ? restoration : nil }
                matches = values.channels; total = values.total; nextOffset = values.nextOffset
                windowStart = offset; loadedRequest = current; loadedConnection = connection
                loadedGeneration = source.generation; visibleIDs = []; filtering = false; restoration = nil
                lastAnchor = anchor
                if let anchor, matches.contains(where: { $0.id == anchor }) { scrollTarget = ScrollTarget(id: anchor) }
                remember()

            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, current == request else { return }
                filtering = false
                model.errorMessage = AppModel.message(for: error)
            }
        }
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { restoredBookmark = nil; scrollTarget = nil }
            if phase == .idle { remember() }
        }
        .onChange(of: visibleIDs) { _, _ in
            if let target = scrollTarget, visibleIDs.contains(target.id) { scrollTarget = nil }
            else { restoreScroll(using: proxy) }
            bookmarkTask?.cancel()
            bookmarkTask = Task {
                do {
                    try await Task.sleep(for: .milliseconds(300))
                    remember()
                } catch {}
            }
        }
        .onDisappear { remember(); bookmarkTask?.cancel(); pageTask?.cancel() }
        .onChange(of: scrollTarget) { _, _ in
            if !visibleIDs.isEmpty { restoreScroll(using: proxy) }
        }
        }
    }

    private func restoreScroll(using proxy: ScrollViewProxy) {
        guard let target = scrollTarget, !restoringScroll else { return }
        let current = request
        restoringScroll = true
        DispatchQueue.main.async {
            restoringScroll = false
            guard target == scrollTarget, current == request, matches.contains(where: { $0.id == target.id }) else { return }
            proxy.scrollTo(target.id, anchor: .center)
        }
    }

    private func remember() {
        guard let connection = loadedConnection, let generation = loadedGeneration else { return }
        var state = BrowseState(categoryID: categoryID, query: search, generation: generation)
        if loadedRequest?.category == categoryID, loadedRequest?.search == search {
            if let restoredBookmark {
                // List's initial layout must not overwrite a restored bookmark
                // before the user scrolls, including during a cold launch.
                state.anchorID = restoredBookmark.anchorID
                state.pageOffset = restoredBookmark.pageOffset
                model.rememberBrowseState(state, connection: connection, kind: kind)
                return
            }
            state.pageOffset = windowStart
            let anchor = matches.first(where: { visibleIDs.contains($0.id) })?.id ?? lastAnchor
            if let anchor, let index = matches.firstIndex(where: { $0.id == anchor }) {
                state.anchorID = anchor
                state.pageOffset = (windowStart + index) / 100 * 100
                lastAnchor = anchor
            }
        }
        model.rememberBrowseState(state, connection: connection, kind: kind)
    }

    private func loadMore(previous: Bool = false) {
        guard !paging, let source = model.source else { return }
        let offset: Int
        if previous { guard windowStart > 0 else { return }; offset = max(0, windowStart - 100) }
        else { guard let nextOffset else { return }; offset = nextOffset }
        let current = request
        let anchor = matches.first(where: { visibleIDs.contains($0.id) })?.id
        paging = true
        pageTask = Task {
            defer { if current == request { paging = false } }
            do {
                let page = try await model.page(source, categoryID: current.category, query: current.search, offset: offset)
                guard !Task.isCancelled, current == request else { return }
                if previous {
                    matches = page.channels + matches; windowStart = offset
                    if let anchor { scrollTarget = ScrollTarget(id: anchor) }
                } else {
                    matches += page.channels; nextOffset = page.nextOffset
                }
                total = page.total
                remember()
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, current == request else { return }
                model.errorMessage = AppModel.message(for: error)
            }
        }
    }
}

private struct LibraryRow: View {
    let channel: Channel
    var body: some View {
        HStack(spacing: 14) {
            ChannelArtwork(channel: channel).frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: channel.displayTitle).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
                if let group = channel.group {
                    Text(verbatim: group).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if channel.seriesID == nil {
                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }.padding(.vertical, 5).contentShape(Rectangle())
    }
}

private struct ChannelArtwork: View {
    let channel: Channel
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(Color(uiColor: .tertiarySystemGroupedBackground))
            if let url = channel.artworkURL {
                AsyncImage(url: url) { image in image.resizable().scaledToFit() } placeholder: {
                    Image(systemName: channel.kind.symbol).font(.title3).foregroundStyle(.secondary)
                }.padding(6)
            } else { Image(systemName: channel.kind.symbol).font(.title3).foregroundStyle(.secondary) }
        }.clipShape(RoundedRectangle(cornerRadius: 14)).accessibilityHidden(true)
    }
}

private struct SettingsView: View {
    @ObservedObject var model: AppModel
    @Binding var adding: Bool
    @Binding var diagnostics: Bool
    @State private var removing = false
    @State private var upgrade = false
    @AppStorage("settings.appearance") private var appearance = AppAppearance.system
    @Environment(\.openURL) private var openURL

    private var appVersion: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "—"
        let build = info["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Connection saved", systemImage: "checkmark.shield.fill").foregroundStyle(.secondary).font(.subheadline.weight(.semibold))
                    Text(verbatim: model.connection?.playlistName ?? "").font(.title2.bold()).textSelection(.enabled)
                    Text(model.connection?.isXtream == true ? "Xtream account · stored on this iPhone" : "M3U playlist · stored on this iPhone")
                        .font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 6)
                Button("Add playlist", systemImage: "plus") { adding = true }
                    .accessibilityIdentifier("settingsAddPlaylist")
                Button("Refresh playlist", systemImage: "arrow.clockwise") { model.refresh() }
                    .disabled(model.loading).accessibilityIdentifier("refreshPlaylist")
                if let connection = model.connection, !connection.isXtream,
                   let suggestion = try? PlaylistInput(connection.url.absoluteString), suggestion.suggestedXtream != nil {
                    Button("Use Xtream", systemImage: "sparkles") { upgrade = true }
                }
            } header: { Text("Playlist") }
            footer: { Text("Your current connection stays saved until a new one connects successfully.") }
            if model.loading { Section { HStack { ProgressView(); Text("Loading playlist…"); Spacer(); Button("Cancel") { model.cancelImport() } } } }
            SubscriptionSection()
            Section {
                Picker(selection: $appearance) {
                    ForEach(AppAppearance.allCases, id: \.self) { option in
                        Text(verbatim: option.title).tag(option)
                    }
                } label: { Label("Appearance", systemImage: "circle.lefthalf.filled") }
                .pickerStyle(.navigationLink).accessibilityIdentifier("appearanceSetting")

                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: { Label("App language", systemImage: "globe") }
                    .accessibilityIdentifier("appLanguageSetting")
                Button("Playback checks", systemImage: "slider.horizontal.3") { diagnostics = true }
                    .accessibilityIdentifier("diagnostics")
            } header: { Text("General") }
            footer: { Text("Change the app language in iPhone Settings.") }

            Section {
                LabeledContent("Version", value: appVersion).accessibilityIdentifier("appVersion")
                Text("IPTV player. Content is supplied by your provider.")
                    .font(.footnote).foregroundStyle(.secondary)
                Label("Connection details are stored securely in this iPhone’s Keychain.", systemImage: "lock.shield")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: { Text("About") }
            Section {
                Button("Remove playlist", systemImage: "trash", role: .destructive) { removing = true }
                    .tint(.red)
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Remove this saved connection?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove playlist", role: .destructive) { model.removeConnection() }
        }
        .alert("Use Xtream instead?", isPresented: $upgrade) {
            Button("Use Xtream") {
                if let connection = model.connection,
                   var suggested = try? PlaylistInput(connection.url.absoluteString).suggestedXtream {
                    suggested.name = connection.name
                    model.connect(suggested)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This link contains Xtream sign-in details. Xtream can provide separate live, movie, and series libraries with provider categories and episode lists. Your provider must support its API. You can keep the original M3U playlist instead.") }
    }
}

private struct SeriesView: View {
    @ObservedObject var model: AppModel
    let series: Channel
    let connection: PlaylistConnection
    @State private var episodes: [Channel] = []
    @State private var loading = true
    @State private var error: String?
    @State private var retry = 0
    @State private var source: LibrarySource?
    @State private var nextOffset: Int?
    @State private var pageTask: Task<Void, Never>?
    @State private var paging = false
    var body: some View {
        List {
            Section {
                Label("Choose an episode to watch", systemImage: "rectangle.stack")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Section {
                ForEach(episodes) { episode in
                    Button {
                        guard let url = episode.url else { return }
                        model.playback.play(url: url, title: episode.displayTitle, using: .vlc)
                    } label: { LibraryRow(channel: episode) }
                        .buttonStyle(.plain).accessibilityIdentifier("episode-\(episode.id)")
                }
                if nextOffset != nil { Button("Show more") { loadMore() }.disabled(paging) }
            }
            if let error, !episodes.isEmpty {
                Section { Text(verbatim: error).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle(series.displayTitle).navigationBarTitleDisplayMode(.inline)
        .overlay {
            if loading { ProgressView("Loading episodes…") }
            else if episodes.isEmpty {
                ContentUnavailableView {
                    Label("No episodes available", systemImage: "rectangle.stack")
                } description: { Text(verbatim: error ?? String(localized: "Your provider hasn't supplied playable episodes for this series.")) }
                actions: { Button("Reload playlist") { retry += 1 } }
            }
        }
        .task(id: retry) {
            pageTask?.cancel(); paging = false
            loading = true; error = nil
            do {
                if retry == 0, let cached = try? await model.cachedEpisodes(for: series, connection: connection) {
                    try await show(cached)
                    loading = false
                    if cached.isFresh { return }
                }
                let result = try await model.episodeSource(for: series, connection: connection, refresh: retry > 0)
                try await show(result)
                loading = false
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self.error = AppModel.message(for: error); loading = false
            }
        }
        .onDisappear { pageTask?.cancel() }
    }

    @MainActor
    private func show(_ result: LibrarySource) async throws {
        let page = try await model.page(result)
        try Task.checkCancellation()
        pageTask?.cancel(); paging = false
        source = result; episodes = page.channels; nextOffset = page.nextOffset
    }

    private func loadMore() {
        guard !paging, let source, let offset = nextOffset else { return }
        paging = true
        pageTask = Task {
            defer { paging = false }
            do {
                let page = try await model.page(source, offset: offset)
                guard !Task.isCancelled else { return }
                episodes += page.channels; nextOffset = page.nextOffset
            } catch is CancellationError {
            } catch { self.error = AppModel.message(for: error) }
        }
    }
}

private struct PlayerPresentation: ViewModifier {
    @ObservedObject var playback: PlaybackCoordinator
    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $playback.presented, onDismiss: { playback.phoneDismissed() }) {
            PlayerView(playback: playback)
        }
    }
}
