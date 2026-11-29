import SwiftUI

extension ContentKind {
    var title: String {
        switch self {
        case .live: String(localized: "content.live")
        case .movie: String(localized: "content.movies")
        case .series: String(localized: "content.series")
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

struct LibraryView: View {
    @ObservedObject var model: AppModel
    @State private var adding = false
    @State private var diagnostics = false
    @State private var choosingCategory = false
    @State private var categoryID: String?
    @State private var search = ""
    @State private var confirmRemoval = false
    @Environment(\.scenePhase) private var phase

    private var categoryName: String {
        guard let categoryID else { return String(localized: "category.all") }
        return model.categories.first { $0.id == categoryID }?.name ?? String(localized: "category.uncategorized")
    }
    private var filtered: [Channel] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.channels.filter {
            (categoryID == nil || ($0.categoryID ?? CategoryOrganizer.uncategorized) == categoryID)
            && (query.isEmpty || $0.name.localizedStandardContains(query) || ($0.group?.localizedStandardContains(query) ?? false))
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.connection == nil {
                    ContentUnavailableView {
                        Label("library.empty.title", systemImage: "play.rectangle.on.rectangle")
                    } description: {
                        Text("library.empty.body")
                    } actions: {
                        Button("playlist.add") { adding = true }
                            .buttonStyle(.borderedProminent).disabled(model.loading)
                            .accessibilityIdentifier("addPlaylist")
                    }
                } else {
                    connectedLibrary
                }
            }
            .navigationTitle("Harbor")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("diagnostics.title", systemImage: "slider.horizontal.3") { diagnostics = true }
                        .accessibilityIdentifier("diagnostics")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("playlist.add", systemImage: "plus") { adding = true }
                        if model.connection != nil {
                            Button("playlist.refresh", systemImage: "arrow.clockwise") { model.refresh() }
                            Button("playlist.remove", systemImage: "trash", role: .destructive) { confirmRemoval = true }
                        }
                    } label: { Image(systemName: "plus.circle") }
                    .accessibilityLabel("playlist.options")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if model.loading {
                    HStack {
                        ProgressView()
                        Text("playlist.loading").font(.subheadline)
                        Spacer()
                        Button("action.cancel") { model.cancelImport() }
                    }.padding().background(.regularMaterial)
                }
            }
            .sheet(isPresented: $adding) { AddPlaylistView(model: model) }
            .sheet(isPresented: $diagnostics) { DiagnosticsView(playback: model.playback) }
            .sheet(isPresented: $choosingCategory) {
                CategoryPicker(categories: model.categories, selected: $categoryID)
            }
            .confirmationDialog("playlist.remove.confirm", isPresented: $confirmRemoval, titleVisibility: .visible) {
                Button("playlist.remove", role: .destructive) { model.removeConnection() }
            }
            .alert("error.title", isPresented: Binding(get: { model.errorMessage != nil && !adding }, set: { if !$0 && !adding { model.errorMessage = nil } })) {
                Button("action.ok", role: .cancel) { model.errorMessage = nil }
            } message: { Text(verbatim: model.errorMessage ?? "") }
            .onChange(of: model.selectedKind) { _, _ in categoryID = nil; search = "" }
            .onChange(of: model.connection) { _, _ in categoryID = nil; search = "" }
            .onChange(of: model.categories) { _, values in
                if let categoryID, !values.contains(where: { $0.id == categoryID }) { self.categoryID = nil }
            }
        }
        .modifier(PlayerPresentation(playback: model.playback))
        .onChange(of: phase) { _, value in
            if value == .background { model.playback.phoneBackgrounded() }
        }
    }

    private var connectedLibrary: some View {
        VStack(spacing: 0) {
            Picker("content.section", selection: Binding(get: { model.selectedKind }, set: { model.selectKind($0) })) {
                ForEach(ContentKind.allCases, id: \.self) { kind in
                    Text(verbatim: kind.title).tag(kind)
                }
            }.pickerStyle(.segmented).accessibilityIdentifier("libraryKind").padding(.horizontal).padding(.top, 8)
            HStack {
                Button { choosingCategory = true } label: {
                    Label(categoryName, systemImage: "line.3.horizontal.decrease")
                        .lineLimit(1)
                }.accessibilityIdentifier("chooseCategory")
                Spacer()
                Text(filtered.count, format: .number).monospacedDigit().foregroundStyle(.secondary)
            }.padding(.horizontal).padding(.vertical, 12)
            List {
                Section {
                    HStack {
                        Label(model.connection?.displayName ?? "", systemImage: "link")
                        Spacer()
                        Text(model.connection?.isXtream == true ? "Xtream" : "M3U")
                    }.font(.caption).foregroundStyle(.secondary)
                    if model.warningCount > 0 {
                        Text("playlist.warnings \(model.warningCount)").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    ForEach(filtered) { channel in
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
                            .disabled(channel.url == nil)
                            .accessibilityIdentifier("channel-\(channel.id)")
                        }
                    }
                } header: { Text(verbatim: model.selectedKind.title) }
            }
            .overlay {
                if filtered.isEmpty && !model.loading {
                    if !search.isEmpty { ContentUnavailableView.search(text: search) }
                    else {
                        ContentUnavailableView {
                            Label("library.noItems", systemImage: model.selectedKind.symbol)
                        } description: { Text("library.noItems.help") }
                        actions: { Button("playlist.retry") { model.refresh() } }
                    }
                }
            }
            .refreshable { model.refresh() }
        }
        .searchable(text: $search, prompt: "library.search")
    }
}

private struct LibraryRow: View {
    let channel: Channel
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: channel.kind.symbol)
                .font(.title3).foregroundStyle(.teal).frame(width: 40, height: 40)
                .background(.teal.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: channel.name).foregroundStyle(.primary)
                if let group = channel.group {
                    Text(verbatim: group).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if channel.seriesID == nil { Image(systemName: "play.fill").font(.caption).foregroundStyle(.tertiary) }
        }
    }
}

private struct CategoryPicker: View {
    let categories: [LibraryCategory]
    @Binding var selected: String?
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    var body: some View {
        NavigationStack {
            List {
                Button {
                    selected = nil; dismiss()
                } label: { Label("category.all", systemImage: selected == nil ? "checkmark.circle.fill" : "circle") }
                .accessibilityIdentifier("category-all")
                ForEach(categories.filter { search.isEmpty || ($0.name ?? String(localized: "category.uncategorized")).localizedStandardContains(search) }) { category in
                    Button {
                        selected = category.id; dismiss()
                    } label: {
                        HStack {
                            Text(verbatim: category.name ?? String(localized: "category.uncategorized"))
                            Spacer()
                            Text(category.count, format: .number).foregroundStyle(.secondary)
                            if selected == category.id { Image(systemName: "checkmark") }
                        }
                    }.accessibilityIdentifier("category-\(category.id)")
                }
            }
            .searchable(text: $search, prompt: "category.search")
            .navigationTitle("category.title").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("action.done") { dismiss() } }
        }
    }
}

private struct AddPlaylistView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var username = ""
    @State private var password = ""
    @State private var xtream = false
    @State private var submitted = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("source.type", selection: $xtream) {
                        Text("M3U").tag(false)
                        Text("Xtream").tag(true)
                    }.pickerStyle(.segmented).disabled(model.loading)
                    .accessibilityIdentifier("sourceType")
                    TextField(xtream ? "xtream.server" : "playlist.url", text: $input)
                        .keyboardType(.URL).textContentType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("playlistURL")
                    if xtream {
                        TextField("xtream.username", text: $username)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("xtreamUsername")
                        SecureField("xtream.password", text: $password)
                            .accessibilityIdentifier("xtreamPassword")
                    }
                    Button("playlist.connect") {
                        submitted = true
                        if xtream { model.connectXtream(server: input, username: username, password: password) }
                        else { model.connect(input) }
                    }
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.loading)
                    .accessibilityIdentifier("connectPlaylist")
                } footer: { Text("playlist.privacy") }
                if model.loading { HStack { ProgressView(); Text("playlist.loading") } }
                if let message = model.errorMessage, submitted { Text(verbatim: message).foregroundStyle(.red) }
                Section { Text("playlist.httpNotice") }
            }
            .navigationTitle("playlist.add").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        if submitted { model.cancelImport() }
                        model.errorMessage = nil
                        dismiss()
                    }
                }
            }
            .interactiveDismissDisabled(model.loading)
            .onChange(of: model.loading) { old, new in
                if old && !new && submitted && model.errorMessage == nil { dismiss() }
            }
        }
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
    var body: some View {
        List(episodes) { episode in
            Button {
                guard let url = episode.url else { return }
                model.playback.play(url: url, title: episode.name, using: .vlc)
            } label: { LibraryRow(channel: episode) }
            .accessibilityIdentifier("episode-\(episode.id)")
        }
        .navigationTitle(series.name).navigationBarTitleDisplayMode(.inline)
        .overlay {
            if loading { ProgressView("series.loading") }
            else if episodes.isEmpty {
                ContentUnavailableView {
                    Label("series.empty", systemImage: "rectangle.stack")
                } description: { Text(verbatim: error ?? String(localized: "series.empty.help")) }
                actions: { Button("playlist.retry") { retry += 1 } }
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
