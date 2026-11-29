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

private enum LibraryTab: String, CaseIterable {
    case live, movie, series, connection
    var kind: ContentKind? { ContentKind(rawValue: rawValue) }
    var title: String { kind?.title ?? String(localized: "Connection") }
    var symbol: String { kind?.symbol ?? "person.crop.circle" }
}

struct LibraryView: View {
    @ObservedObject var model: AppModel
    @State private var tab = LibraryTab.live
    @State private var adding = false
    @State private var diagnostics = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if model.connection == nil {
                NavigationStack {
                    WelcomeView { adding = true }
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Help and playback checks", systemImage: "questionmark.circle") { diagnostics = true }
                                    .labelStyle(.iconOnly)
                            }
                        }
                }
            } else {
                TabView(selection: $tab) {
                    ForEach(LibraryTab.allCases, id: \.self) { item in
                        NavigationStack {
                            if item == .connection {
                                ConnectionView(model: model, adding: $adding, diagnostics: $diagnostics)
                            } else if item == tab {
                                LibraryBrowser(model: model)
                                    .toolbar {
                                        ToolbarItem(placement: .topBarTrailing) {
                                            Menu {
                                                Button("Add playlist", systemImage: "plus") { adding = true }
                                                Button("Refresh playlist", systemImage: "arrow.clockwise") { model.refresh() }
                                            } label: { Image(systemName: "ellipsis.circle") }
                                            .accessibilityLabel("Playlist options")
                                        }
                                    }
                            }
                        }
                        .tabItem { Label(item.title, systemImage: item.symbol) }
                        .tag(item)
                    }
                }
                .onChange(of: tab) { _, value in
                    if let kind = value.kind { model.selectKind(kind) }
                }
            }
        }
        .tint(HarborStyle.accent)
        .sheet(isPresented: $adding) { AddPlaylistView(model: model) }
        .sheet(isPresented: $diagnostics) { DiagnosticsView(playback: model.playback) }
        .alert("Couldn't continue", isPresented: Binding(get: { model.errorMessage != nil && !adding }, set: { if !$0 && !adding { model.errorMessage = nil } })) {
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

private struct WelcomeView: View {
    let add: () -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 22) {
                    Image(systemName: "play.rectangle.on.rectangle.fill")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(.secondary)
                        .padding(18).background(HarborStyle.canvas, in: RoundedRectangle(cornerRadius: 24))
                        .accessibilityHidden(true)
                    Text("Harbor").font(.system(.title3, design: .rounded, weight: .semibold)).foregroundStyle(.secondary)
                    Text("Your TV.\nA calmer place.").font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                    Text("Live channels, movies, and series. Your library, beautifully within reach.").font(.body).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 16) {
                        Label("Live TV", systemImage: "play.tv")
                        Label("Movies", systemImage: "film")
                        Label("Series", systemImage: "rectangle.stack")
                    }.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(28).frame(maxWidth: .infinity, alignment: .leading)
                .background(HarborStyle.card, in: RoundedRectangle(cornerRadius: 30))
                VStack(alignment: .leading, spacing: 20) {
                    Text("Set up in a moment").font(.title2.bold())
                    SetupFeature(symbol: "link", title: "Bring your own source", detail: "Paste a playlist link or sign in with Xtream.")
                    SetupFeature(symbol: "square.grid.2x2", title: "Find your next watch", detail: "Browse clear categories and search your library.")
                    SetupFeature(symbol: "lock.shield", title: "Saved on your iPhone", detail: "Your connection stays with you, on this device.")
                }.padding(.horizontal, 8)
                Text("Harbor is a player. A playlist or provider account is required; no content is included.").font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)
            }.padding(22).frame(maxWidth: 600).frame(maxWidth: .infinity)
        }.background(HarborStyle.canvas).toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) {
                Button(action: add) {
                    HStack { Text("Add playlist"); Spacer(); Image(systemName: "arrow.right") }
                        .font(.headline).padding(.vertical, 10)
                }.buttonStyle(.borderedProminent).controlSize(.large)
                    .accessibilityIdentifier("addPlaylist")
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(.regularMaterial)
            }
    }
}

private struct SetupFeature: View {
    let symbol: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var body: some View {
        HStack(alignment: .top, spacing: 15) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.secondary).frame(width: 28).padding(.top, 3)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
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
    @State private var categoryID: String?
    @State private var search = ""
    @State private var choosingCategory = false
    @State private var matches: [Channel] = []
    @State private var displayed = 100
    @State private var filtering = true

    private var request: BrowseRequest {
        BrowseRequest(revision: model.libraryRevision, kind: model.selectedKind, category: categoryID, search: search)
    }
    private var categoryName: String {
        guard let categoryID else { return String(localized: "All categories") }
        return model.categories.first { $0.id == categoryID }?.name ?? String(localized: "Uncategorized")
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        Label(model.connection?.displayName ?? "", systemImage: "link")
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
                        Text(matches.count, format: .number).monospacedDigit().font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button { choosingCategory = true } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "line.3.horizontal.decrease")
                            Text(verbatim: categoryName).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.down").font(.caption.weight(.bold))
                        }.font(.subheadline.weight(.semibold)).padding(14)
                            .background(HarborStyle.card, in: RoundedRectangle(cornerRadius: 16))
                    }.buttonStyle(.plain).accessibilityIdentifier("chooseCategory")
                }.padding(.vertical, 6)
            }.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 0))

            if model.loading {
                Section { HStack(spacing: 12) { ProgressView(); Text("Loading playlist…"); Spacer(); Button("Cancel") { model.cancelImport() } } }
            }
            if !filtering && !matches.isEmpty {
                Section {
                    ForEach(matches.prefix(displayed)) { channel in
                        if channel.seriesID != nil, let connection = model.connection {
                            NavigationLink {
                                SeriesView(model: model, series: channel, connection: connection)
                            } label: { LibraryRow(channel: channel) }
                                .accessibilityIdentifier("channel-\(channel.id)")
                        } else {
                            Button {
                                guard let url = channel.url else { return }
                                model.playback.play(url: url, title: channel.name, using: .vlc)
                            } label: { LibraryRow(channel: channel) }
                                .buttonStyle(.plain).disabled(channel.url == nil)
                                .accessibilityIdentifier("channel-\(channel.id)")
                        }
                    }
                    if displayed < matches.count {
                        Button("Show more") { displayed += 100 }
                            .frame(maxWidth: .infinity, minHeight: 44).accessibilityIdentifier("loadMore")
                    }
                } header: { Text(verbatim: categoryName) }
            } else if !model.loading {
                Section {
                    if filtering { ProgressView().frame(maxWidth: .infinity, minHeight: 140) }
                    else if !search.isEmpty { ContentUnavailableView.search(text: search) }
                    else {
                        ContentUnavailableView {
                            Label("Nothing here yet", systemImage: model.selectedKind.symbol)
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
        .listStyle(.insetGrouped).scrollContentBackground(.hidden).background(HarborStyle.canvas)
        .navigationTitle(model.selectedKind.title)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search titles or categories")
        .refreshable { await model.refreshAndWait() }
        .onChange(of: model.categories) { _, categories in
            if let categoryID, !categories.contains(where: { $0.id == categoryID }) { self.categoryID = nil }
        }
        .sheet(isPresented: $choosingCategory) {
            CategoryPicker(categories: model.categories, total: model.channels.count, selected: $categoryID)
        }
        .task(id: request) {
            let current = request
            filtering = true
            do {
                if !current.search.isEmpty { try await Task.sleep(for: .milliseconds(180)) }
                guard let section = model.section else { matches = []; filtering = false; return }
                let work = Task.detached(priority: .userInitiated) {
                    try section.matching(categoryID: current.category, query: current.search)
                }
                let values = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled, current == request else { return }
                matches = values; displayed = 100; filtering = false
            } catch { /* A newer selection owns the next result. */ }
        }
    }
}

private struct LibraryRow: View {
    let channel: Channel
    var body: some View {
        HStack(spacing: 14) {
            ChannelArtwork(channel: channel).frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: channel.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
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

private struct CategoryPicker: View {
    let categories: [LibraryCategory]
    let total: Int
    @Binding var selected: String?
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    var body: some View {
        NavigationStack {
            List {
                if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    categoryButton(id: nil, name: String(localized: "All categories"), count: total)
                        .accessibilityIdentifier("category-all")
                }
                ForEach(categories.filter { search.isEmpty || ($0.name ?? String(localized: "Uncategorized")).localizedStandardContains(search) }) { category in
                    categoryButton(id: category.id, name: category.name ?? String(localized: "Uncategorized"), count: category.count)
                        .accessibilityIdentifier("category-\(category.id)")
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search categories")
            .navigationTitle("Categories").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.presentationDragIndicator(.visible)
    }
    private func categoryButton(id: String?, name: String, count: Int) -> some View {
        Button { selected = id; dismiss() } label: {
            HStack(spacing: 12) {
                Image(systemName: selected == id ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected == id ? HarborStyle.accent : Color.secondary)
                Text(verbatim: name).foregroundStyle(.primary)
                Spacer()
                Text(count, format: .number).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }.padding(.vertical, 6)
        }.accessibilityAddTraits(selected == id ? .isSelected : [])
    }
}

private struct ConnectionView: View {
    @ObservedObject var model: AppModel
    @Binding var adding: Bool
    @Binding var diagnostics: Bool
    @State private var removing = false
    @State private var upgrade = false
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Connection saved", systemImage: "checkmark.shield.fill").foregroundStyle(.secondary).font(.subheadline.weight(.semibold))
                    Text(verbatim: model.connection?.displayName ?? "").font(.title2.bold()).textSelection(.enabled)
                    Text(model.connection?.isXtream == true ? "Xtream account · stored on this iPhone" : "M3U playlist · stored on this iPhone")
                        .font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 10)
            }
            Section {
                Button("Refresh playlist", systemImage: "arrow.clockwise") { model.refresh() }.disabled(model.loading)
                Button("Change connection", systemImage: "arrow.triangle.2.circlepath") { adding = true }
                if let connection = model.connection, !connection.isXtream,
                   let suggestion = try? PlaylistInput(connection.url.absoluteString), suggestion.suggestedXtream != nil {
                    Button("Use Xtream", systemImage: "sparkles") { upgrade = true }
                }
            } footer: { Text("Your current connection stays saved until a new one connects successfully.") }
            if model.loading { Section { HStack { ProgressView(); Text("Loading playlist…"); Spacer(); Button("Cancel") { model.cancelImport() } } } }
            Section {
                Label("Saved on your iPhone", systemImage: "lock.shield")
                Text("Your connection and credentials stay in this app's Keychain on this device. They aren't synced. Use a source you're allowed to access.").font(.footnote).foregroundStyle(.secondary)
                Button("Playback checks", systemImage: "slider.horizontal.3") { diagnostics = true }
                    .accessibilityIdentifier("diagnostics")
            }
            Section {
                Button("Remove playlist", systemImage: "trash", role: .destructive) { removing = true }
            }
        }
        .navigationTitle("Connection")
        .confirmationDialog("Remove this saved connection?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove playlist", role: .destructive) { model.removeConnection() }
        }
        .alert("Use Xtream instead?", isPresented: $upgrade) {
            Button("Use Xtream") {
                if let connection = model.connection,
                   let suggested = try? PlaylistInput(connection.url.absoluteString).suggestedXtream { model.connect(suggested) }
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
    @State private var displayed = 100
    var body: some View {
        List {
            Section {
                Label("Choose an episode to watch", systemImage: "rectangle.stack")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Section {
                ForEach(episodes.prefix(displayed)) { episode in
                    Button {
                        guard let url = episode.url else { return }
                        model.playback.play(url: url, title: episode.name, using: .vlc)
                    } label: { LibraryRow(channel: episode) }
                        .buttonStyle(.plain).accessibilityIdentifier("episode-\(episode.id)")
                }
                if displayed < episodes.count { Button("Show more") { displayed += 100 } }
            }
        }
        .navigationTitle(series.name).navigationBarTitleDisplayMode(.inline)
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
            loading = true; error = nil
            do {
                let result = try await model.episodes(for: series, connection: connection)
                guard !Task.isCancelled else { return }
                episodes = result; loading = false
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self.error = AppModel.message(for: error); loading = false
            }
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
