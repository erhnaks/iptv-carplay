import SwiftUI

/// Visible artwork requests coalesce into bounded SQL batches. No full-history cache or per-poster query.
@MainActor
final class WatchProgressModel: ObservableObject {
    @Published private(set) var revision: UInt64 = 0
    @Published private(set) var unavailable = false
    private let store = WatchProgressStore()
    private var pending: [(WatchProgressRequest, CheckedContinuation<WatchProgress?, Never>)] = []
    private var readTask: Task<Void, Never>?
    private var writeTail: Task<Void, Never>?
    private var pendingWrites: [(WatchProgress, WatchProgressRequest)] = []

    func load(_ request: WatchProgressRequest) async -> WatchProgress? {
        await withCheckedContinuation { continuation in
            pending.append((request, continuation))
            guard readTask == nil else { return }
            readTask = Task {
                try? await Task.sleep(for: .milliseconds(10))
                let batch = pending
                pending.removeAll(); readTask = nil
                // A close/reopen must see the latest submitted checkpoint, even before its disk write finishes.
                await writeTail?.value
                do {
                    let values = try await store.load(batch.map(\.0))
                    for (entry, value) in zip(batch, values) { entry.1.resume(returning: value) }
                } catch {
                    unavailable = true
                    for entry in batch { entry.1.resume(returning: nil) }
                }
            }
        }
    }

    func loadForPlayback(_ request: WatchProgressRequest) async throws -> WatchProgress? {
        await writeTail?.value
        do { return try await store.load([request]).first ?? nil }
        catch { unavailable = true; throw error }
    }

    func save(_ value: WatchProgress, request: WatchProgressRequest) {
        if let index = pendingWrites.firstIndex(where: { $0.1.connection == request.connection && $0.1.item == request.item && $0.1.series == request.series }) {
            pendingWrites[index] = (value, request)
        } else { pendingWrites.append((value, request)) }
        guard writeTail == nil else { return }
        let background = UIApplication.shared.beginBackgroundTask(withName: "Save watch progress") { [weak self] in
            Task { @MainActor in self?.writeTail?.cancel() }
        }
        writeTail = Task {
            defer {
                writeTail = nil
                if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
            }
            while !pendingWrites.isEmpty, !Task.isCancelled {
                let (value, request) = pendingWrites.removeFirst()
                do {
                    try await store.save(value, for: request)
                    unavailable = false
                    revision &+= 1
                } catch { unavailable = true }
            }
        }
    }

}

/// Same minimal bottom-edge treatment for shelf/grid posters, detail heroes and episode thumbnails.
struct WatchProgressOverlay: View {
    @ObservedObject var progress: WatchProgressModel
    let channel: Channel
    let connection: PlaylistConnection
    var series: Channel? = nil
    @State private var value: WatchProgress?
    @State private var installedRequest: WatchProgressRequest?

    private struct Load: Equatable { let revision: UInt64; let request: WatchProgressRequest }
    private var request: WatchProgressRequest { WatchProgressRequest(channel: channel, connection: connection, series: series) }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let value, installedRequest == request {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(.black.opacity(0.55))
                        Rectangle().fill(Color.accentColor).frame(width: geometry.size.width * value.fraction)
                    }
                }
                .frame(height: 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(channel.seriesID == nil ? String(localized: "Watch progress") : String(localized: "Episode progress"))
                .accessibilityValue(Text(value.fraction, format: .percent.precision(.fractionLength(0))))
                .accessibilityIdentifier("watchProgress-\(channel.id)")
                if value.completed {
                    Image(systemName: "checkmark.circle.fill").font(.caption.weight(.semibold))
                        .foregroundStyle(.white).padding(5).background(.black.opacity(0.65), in: Capsule())
                        .padding(6).frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityLabel(channel.seriesID == nil ? String(localized: "Watched") : String(localized: "Episode watched"))
                        .accessibilityIdentifier("watched-\(channel.id)")
                }
            }
        }
        .allowsHitTesting(false)
        .task(id: Load(revision: progress.revision, request: request)) {
            let loaded = await progress.load(request)
            guard !Task.isCancelled, !(loaded == nil && progress.unavailable) else { return }
            value = loaded
            installedRequest = request
        }
    }
}
