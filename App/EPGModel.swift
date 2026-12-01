import Combine
import Foundation

/// Guide UI state is independent of catalogue loading. Only visible Live TV rows
/// register for one coalesced database batch; rows never issue provider requests.
@MainActor
final class EPGModel: ObservableObject {
    @Published private(set) var refreshing = false
    @Published private(set) var available = false
    @Published private(set) var savedAt: Date?
    @Published private(set) var failed = false
    @Published private(set) var programmes: [Int: EPGNowNext] = [:]
    private let repository = EPGRepository()
    private var connection: PlaylistConnection?
    private var sourceURL: URL?
    private var identity: Data?
    @Published private(set) var revision = UUID()
    private var visible: [Int: Channel] = [:]
    private var removalTask: Task<Void, Never>?
    private var configureTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var lookupTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?

    func configure(_ connection: PlaylistConnection, headers: [String: String]) {
        let source = EPGSource.url(connection: connection, headers: headers)
        let identity = try? PlaylistIdentity.data(for: connection)
        guard self.identity != identity || sourceURL != source else { return }
        reset()
        self.connection = connection; self.identity = identity; sourceURL = source
        available = source != nil
        let revision = self.revision
        let removal = removalTask
        configureTask = Task {
            await removal?.value
            guard !Task.isCancelled, revision == self.revision else { return }
            let cached = try? await repository.cached(connection)
            guard !Task.isCancelled, revision == self.revision else { return }
            savedAt = cached?.savedAt
            scheduleLookup()
            if cached?.isFresh() != true { refresh() }
        }
    }

    func refresh() {
        guard !refreshing, let connection, let sourceURL else { return }
        refreshing = true; failed = false
        let revision = self.revision
        refreshTask = Task {
            defer { if revision == self.revision { refreshing = false; refreshTask = nil } }
            do {
                let snapshot = try await repository.refresh(connection, url: sourceURL)
                guard !Task.isCancelled, revision == self.revision else { return }
                savedAt = snapshot.savedAt
                scheduleLookup()
            } catch {
                guard !Task.isCancelled, revision == self.revision else { return }
                failed = true
            }
        }
    }

    func show(_ channel: Channel, connection: PlaylistConnection?) {
        guard channel.kind == .live, let connection,
              (try? PlaylistIdentity.data(for: connection)) == identity else { return }
        visible[channel.id] = channel
        scheduleLookup()
        if clockTask == nil {
            clockTask = Task {
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                    scheduleLookup()
                }
            }
        }
    }

    func hide(_ channel: Channel) {
        visible[channel.id] = nil
        if visible.isEmpty { clockTask?.cancel(); clockTask = nil }
    }

    private func scheduleLookup() {
        lookupTask?.cancel()
        let revision = self.revision
        let channels = Array(visible.values)
        guard let connection, !channels.isEmpty else { return }
        lookupTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(50))
                let values = try await repository.programmes(for: channels, connection: connection)
                guard !Task.isCancelled, revision == self.revision else { return }
                if values != programmes { programmes = values }
            } catch { /* Missing guides do not block browsing or playback. */ }
        }
    }

    func remove(_ connection: PlaylistConnection) {
        reset()
        let previous = removalTask
        removalTask = Task {
            await previous?.value
            try? await repository.remove(connection)
        }
    }

    private func reset() {
        revision = UUID()
        configureTask?.cancel(); refreshTask?.cancel(); lookupTask?.cancel(); clockTask?.cancel()
        configureTask = nil; refreshTask = nil; lookupTask = nil; clockTask = nil
        if let connection { Task { try? await repository.cancel(connection) } }
        connection = nil; identity = nil; sourceURL = nil
        visible = [:]; programmes = [:]; refreshing = false; available = false; savedAt = nil; failed = false
    }
}
