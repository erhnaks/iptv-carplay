import SwiftUI

/// All category metadata is navigable; only visible rows hydrate poster previews.
struct PosterLibraryView: View {
    @ObservedObject var model: AppModel
    let kind: ContentKind
    @State private var categoryID: String?
    @State private var search = ""
    @State private var choosingCategory = false
    @State private var pendingCollection: LibraryCollection?
    @State private var collectionDestination: LibraryCollection?
    @State private var restored = false
    @State private var loadedGeneration: String?
    @State private var source: LibrarySource?
    @State private var connection: PlaylistConnection?
    @State private var gridBookmark: PosterGridBookmark?
    @State private var shelfAnchor: String?
    @State private var pendingShelf: String?
    @State private var scrollTarget: ShelfTarget?
    @State private var restoringScroll = false
    @State private var viewport = CGRect.zero
    @State private var saveTask: Task<Void, Never>?
    private struct ShelfTarget: Equatable {
        let id: String
        let revision = UUID()
    }
    private var categoryTitle: String {
        categoryID.flatMap { id in source?.categories.first { $0.id == id }?.name }
            ?? String(localized: categoryID == nil ? "All categories" : "Uncategorized")
    }
    private var categories: [LibraryCategory] {
        guard let source else { return [] }
        if source.categories.isEmpty, source.count > 0 {
            return [LibraryCategory(id: "all:", name: String(localized: "All categories"), count: source.count)]
        }
        return source.categories
    }

    var body: some View {
        Group {
            if let source, let connection, !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                PosterCatalogView(model: model, source: source, connection: connection, categoryID: nil,
                                  query: search, bookmark: $gridBookmark)
            } else {
                shelfScroll
            }
        }
        .background(HarborStyle.canvas)
        .navigationTitle(kind.title)
        .toolbar {
            if let source, let connection {
                ToolbarItem(placement:.topBarLeading) {
                    FavouriteDestinationLink(model:model,connection:connection,kind:kind,source:source)
                }
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search titles or categories")
        .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
            CategorySelectorButton(title: categoryTitle) { choosingCategory = true }.padding(16)
        }
        .navigationDestination(item: $collectionDestination) { collection in
            if let source, let connection {
                LibraryCollectionView(model: model, connection: connection, kind: kind, source: source, collection: collection)
            }
        }
        .sheet(isPresented: $choosingCategory, onDismiss: {
            if let pendingCollection { collectionDestination = pendingCollection; self.pendingCollection = nil }
            else if let pendingShelf { scrollTarget = ShelfTarget(id: pendingShelf) }
        }) {
            LibraryCategorySelector(model: model, kind: kind, source: source, connection: connection,
                                    selected: Binding(get: { categoryID }, set: { value in
                categoryID = value; search = ""
                let target = value ?? categories.first?.id
                pendingShelf = target; shelfAnchor = target
                scrollTarget = target.map { ShelfTarget(id: $0) }
                remember()
            }), openCollection: { pendingCollection = $0 })
        }
        .task(id: model.libraryRevision) {
            guard model.selectedKind == kind, let fresh = model.source, let account = model.connection else { return }
            // A navigation return must retain the installed native scroll position.
            if loadedGeneration == fresh.generation, connection == account { return }
            if !restored {
                let saved = await model.browseState(connection: account, kind: kind)
                guard !Task.isCancelled, model.selectedKind == kind else { return }
                let state = saved.reconciled(categories: fresh.categories, generation: fresh.generation)
                categoryID = state.categoryID; search = state.query; gridBookmark = state.posterGrid
                pendingShelf = state.shelfID ?? state.categoryID; shelfAnchor = pendingShelf
                restored = true
            } else {
                if let categoryID, !fresh.categories.contains(where: { $0.id == categoryID }) { self.categoryID = nil }
                if gridBookmark?.generation != fresh.generation { gridBookmark = nil }
                if let shelfAnchor, !fresh.categories.contains(where: { $0.id == shelfAnchor }) { self.shelfAnchor = nil }
            }
            source = fresh; connection = account; loadedGeneration = fresh.generation
            let target = pendingShelf ?? shelfAnchor
            scrollTarget = target.map { ShelfTarget(id: $0) }
            remember()
        }
        .onChange(of: search) { _, _ in
            saveTask?.cancel()
            saveTask = Task { do { try await Task.sleep(for: .milliseconds(300)); remember() } catch {} }
        }
        .onDisappear { remember(); saveTask?.cancel() }
    }

    private var shelfScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if model.loading {
                        HStack { ProgressView(); Text("Loading playlist…"); Spacer(); Button("Cancel") { model.cancelImport() } }
                    }
                    if let source, let connection {
                        ForEach(categories) { category in
                            PosterShelfRow(model: model, source: source, connection: connection,
                                           category: category.id == "all:" ? nil : category, bookmark: $gridBookmark)
                                .id(category.id)
                                .onAppear { restoreScroll(using: proxy) }
                                .onGeometryChange(for: Bool.self) { geometry in
                                    let row = geometry.frame(in: .global)
                                    return viewport.height > 0 && row.minY <= viewport.midY && row.maxY > viewport.midY
                                } action: { visible in
                                    if visible, pendingShelf == nil {
                                        shelfAnchor = category.id
                                        categoryID = category.id == "all:" ? nil : category.id
                                    }
                                }
                        }
                        if categories.isEmpty, !model.loading {
                            ContentUnavailableView {
                                Label("Nothing here yet", systemImage: kind.symbol)
                            } description: { Text("Choose another category or section, or reload your source.") }
                        }
                        if source.warningCount > 0 {
                            Text("\(source.warningCount) import issues found. Some entries or metadata were skipped. Custom playback directives are ignored; some streams may not play.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } else { ProgressView().frame(maxWidth: .infinity, minHeight: 140) }
                }.padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .accessibilityElement(children: .contain).accessibilityIdentifier("posterShelves")
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { viewport = $0 }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { pendingShelf = nil; scrollTarget = nil }
                if phase == .idle { remember() }
            }
            .onChange(of: scrollTarget) { _, _ in restoreScroll(using: proxy) }
            .refreshable { await model.refreshAndWait() }
        }
    }

    private func remember() {
        guard let source, let connection else { return }
        model.rememberBrowseState(BrowseState(categoryID: categoryID, query: search, generation: source.generation,
            shelfID: pendingShelf ?? shelfAnchor, posterGrid: gridBookmark), connection: connection, kind: kind)
    }

    private func restoreScroll(using proxy: ScrollViewProxy) {
        guard let target = scrollTarget, !restoringScroll, categories.contains(where: { $0.id == target.id }) else { return }
        restoringScroll = true
        DispatchQueue.main.async {
            restoringScroll = false
            guard target == scrollTarget else { return }
            proxy.scrollTo(target.id, anchor: .center)
        }
    }
}

private struct PosterShelfRow: View {
    @ObservedObject var model: AppModel
    let source: LibrarySource
    let connection: PlaylistConnection
    let category: LibraryCategory?
    @Binding var bookmark: PosterGridBookmark?
    @ScaledMetric(relativeTo: .body) private var cardWidth = 146.0
    @ScaledMetric(relativeTo: .subheadline) private var titleHeight = 42.0
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var preview: LibraryShelf?
    @State private var posterID: Int?
    @State private var error: String?
    @State private var retry = 0
    @State private var epoch = UUID()
    private var id: String { category?.id ?? "all:" }
    private var title: String { category?.name ?? String(localized: category == nil ? "All categories" : "Uncategorized") }
    private var width: CGFloat { min(300, cardWidth) }
    private var height: CGFloat { width * 1.5 + 8 + titleHeight * (textSize.isAccessibilitySize ? 1.5 : 1) }
    private struct Request: Equatable { let generation: String; let retry: Int }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let header = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
            header {
                Text(verbatim: title).font(.headline).foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                NavigationLink {
                    PosterCatalogView(model: model, source: source, connection: connection, categoryID: category?.id, bookmark: $bookmark)
                        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                } label: { Text("Show All").font(.subheadline).frame(minHeight: 44) }
                    .fixedSize().accessibilityIdentifier("showAll-\(id)")
            }
            if (category?.count ?? source.count) == 0 {
                Text("No items in this category").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 24)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            if let preview {
                                ForEach(preview.channels) { channel in
                                    PosterItemLink(model: model, channel: channel, connection: connection, generation: source.generation).frame(width: width).id(channel.id)
                                }
                            } else if let error {
                                VStack { Text(verbatim: error).font(.footnote); Button("Try again") { retry += 1 } }
                                    .frame(width: width, height: height)
                            } else { ProgressView().frame(width: width, height: height) }
                        }.scrollTargetLayout()
                    }
                    .frame(height: height, alignment: .top).scrollIndicators(.hidden)
                    .scrollPosition(id: Binding(get: { posterID }, set: { if let value = $0 { posterID = value } }), anchor: .leading)
                    .accessibilityElement(children: .contain).accessibilityIdentifier("shelfPosters-\(id)")
                    .onChange(of: preview?.channels.count) { _, count in
                        if let count, count > 0, let posterID {
                            DispatchQueue.main.async { proxy.scrollTo(posterID, anchor: .leading) }
                        }
                    }
                }
            }
        }
        .task(id: Request(generation: source.generation, retry: retry)) {
            let currentEpoch = epoch
            error = nil
            do {
                let result = try await model.shelfPreview(source, category: category)
                guard !Task.isCancelled, currentEpoch == epoch else { return }
                preview = result
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, currentEpoch == epoch else { return }
                self.error = AppModel.message(for: error)
            }
        }
        .onDisappear { epoch = UUID(); preview = nil }
    }
}
