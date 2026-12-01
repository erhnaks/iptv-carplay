import SwiftUI

/// One category action and one selector for Live TV, Movies and Series.
struct CategorySelectorButton: View {
    let title: String
    var isClosing = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: isClosing ? "xmark" : "line.3.horizontal")
                .font(.title3).frame(width: 28, height: 28)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.circle).controlSize(.large).tint(HarborStyle.accent)
        .accessibilityIdentifier(isClosing ? "closeCategories" : "chooseCategory")
        .accessibilityLabel(Text(String(localized: isClosing ? "Close categories" : "Categories")))
        .accessibilityValue(Text(verbatim: title))
    }
}

struct CategorySelector: View {
    let categories: [LibraryCategory]
    let total: Int
    let revision: Int
    @Binding var selected: String?
    var collections: CategoryCollections? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var matches: [LibraryCategory] = []
    @State private var searching = true
    @State private var restoreID: String?
    @State private var searchPresented = false

    private struct Request: Equatable {
        let query: String
        let revision: Int
    }
    private var request: Request { Request(query: search, revision: revision) }
    private func collectionMatches(_ title: String.LocalizationValue, count: Int, minimumCount: Int = 2) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return count >= minimumCount && (query.isEmpty || String(localized: title).localizedStandardContains(query))
    }
    private var hasCollectionMatches: Bool {
        guard let collections else { return false }
        return collectionMatches("Recently watched", count: collections.recentCount)
            || collectionMatches("Favourites", count: collections.favouriteCount, minimumCount: 1)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    if let collections {
                        if collectionMatches("Recently watched", count: collections.recentCount) {
                            Button {
                                collections.open(.recent); dismiss()
                            } label: {
                                HStack {
                                    Label("Recently watched", systemImage: "clock")
                                    Spacer()
                                    Text(collections.recentCount, format: .number).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }.accessibilityIdentifier("category-recents")
                        }
                        if collectionMatches("Favourites", count: collections.favouriteCount, minimumCount: 1) {
                            Button {
                                collections.open(.favourites); dismiss()
                            } label: {
                                HStack {
                                    Label("Favourites", systemImage: "star")
                                    Spacer()
                                    Text(collections.favouriteCount, format: .number).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }.accessibilityIdentifier("category-favourites")
                        }
                    }
                    if searching { ProgressView().frame(maxWidth: .infinity) }
                    else {
                        ForEach(matches) { category in
                            row(id: category.id, name: category.name ?? String(localized: "Uncategorized"), count: category.count)
                                .id(category.id).accessibilityIdentifier("category-\(category.id)")
                        }
                        if matches.isEmpty, !search.isEmpty, !hasCollectionMatches { ContentUnavailableView.search(text: search) }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: restoreID) { _, id in
                    guard let id else { return }
                    // Restore after List has installed the bounded set of rows.
                    DispatchQueue.main.async {
                        guard !searchPresented, search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
                .onChange(of: searchPresented) { _, presented in
                    if !presented, search.isEmpty, let id = restoreID {
                        DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
                    }
                }
                .task(id: request) {
                    let current = request
                    searching = true
                    do {
                        if !current.query.isEmpty { try await Task.sleep(for: .milliseconds(160)) }
                        let unnamed = String(localized: "Uncategorized")
                        let work = Task.detached(priority: .userInitiated) {
                            try CategorySearch.matching(categories, query: current.query, unnamedTitle: unnamed)
                        }
                        let result = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                        guard !Task.isCancelled, current == request else { return }
                        matches = result
                        searching = false
                        restoreID = current.query.isEmpty ? selected : nil
                    } catch { /* The next query/presentation owns the result. */ }
                }
            }
            .searchable(text: $search, isPresented: $searchPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search categories")
            .navigationTitle("Categories").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("All categories") { selected = nil; dismiss() }
                        .accessibilityIdentifier("category-all")
                        .accessibilityValue(Text(total, format: .number))
                        .accessibilityAddTraits(selected == nil ? .isSelected : [])
                }
            }

        }
        .tint(.primary).presentationDragIndicator(.visible)
        .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
            CategorySelectorButton(title: String(localized: "Categories"), isClosing: true) { dismiss() }
                .padding(16)
        }
    }

    private func row(id: String?, name: String, count: Int) -> some View {
        Button { selected = id; dismiss() } label: {
            HStack(spacing: 12) {
                Text(verbatim: name).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if selected == id {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.primary)
                        .accessibilityHidden(true)
                }
                Text(count, format: .number).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }.padding(.vertical, 8).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected == id ? .isSelected : [])
    }
}
