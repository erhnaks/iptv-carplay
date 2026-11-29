import SwiftUI

/// One category action and one selector for Live TV, Movies and Series.
struct CategorySelectorButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "line.3.horizontal.decrease")
                Text(verbatim: title).multilineTextAlignment(.leading).lineLimit(2)
                Spacer(minLength: 8)
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
            }
            .font(.body.weight(.semibold)).foregroundStyle(.white)
            .padding(14).frame(minHeight: 48)
            // Deep red keeps white text readable in both appearances.
            .background(Color(red: 0.72, green: 0.06, blue: 0.13), in: RoundedRectangle(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain).accessibilityIdentifier("chooseCategory")
        .accessibilityLabel(Text("Categories")).accessibilityValue(Text(verbatim: title))
    }
}

struct CategorySelector: View {
    let categories: [LibraryCategory]
    let total: Int
    let revision: Int
    @Binding var selected: String?
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var matches: [LibraryCategory] = []
    @State private var start = 0
    @State private var end = 0
    @State private var searching = true
    @State private var restoreID: String?

    private struct Request: Equatable {
        let query: String
        let revision: Int
    }
    private var request: Request { Request(query: search, revision: revision) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    if searching { ProgressView().frame(maxWidth: .infinity) }
                    else {
                        if start > 0 {
                            Button("Show previous") { start = max(0, start - 100) }
                                .accessibilityIdentifier("categoriesPrevious")
                        }
                        ForEach(matches.dropFirst(start).prefix(max(0, end - start))) { category in
                            row(id: category.id, name: category.name ?? String(localized: "Uncategorized"), count: category.count)
                                .id(category.id).accessibilityIdentifier("category-\(category.id)")
                        }
                        if end < matches.count {
                            Button("Show more") { end = min(matches.count, end + 100) }
                                .accessibilityIdentifier("categoriesMore")
                        }
                        if matches.isEmpty, !search.isEmpty { ContentUnavailableView.search(text: search) }
                    }
                }
                .safeAreaInset(edge: .top) {
                    if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        row(id: nil, name: String(localized: "All categories"), count: total)
                            .padding(.horizontal, 20).padding(.vertical, 4)
                            .background(HarborStyle.canvas).accessibilityIdentifier("category-all")
                    }
                }
                .onChange(of: restoreID) { _, id in
                    guard let id else { return }
                    // Restore after List has installed the bounded set of rows.
                    DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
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
                        let index = current.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? selected.flatMap { id in result.firstIndex { $0.id == id } } ?? 0 : 0
                        start = index / 100 * 100; end = min(result.count, start + 100)
                        searching = false
                        restoreID = current.query.isEmpty ? selected : nil
                    } catch { /* The next query/presentation owns the result. */ }
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search categories")
            .navigationTitle("Categories").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(.red).presentationDragIndicator(.visible)
    }

    private func row(id: String?, name: String, count: Int) -> some View {
        Button { selected = id; dismiss() } label: {
            HStack(spacing: 12) {
                Image(systemName: selected == id ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected == id ? Color.red : .secondary)
                Text(verbatim: name).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(count, format: .number).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }.padding(.vertical, 8).frame(minHeight: 44)
        }
        .accessibilityAddTraits(selected == id ? .isSelected : [])
    }
}
