import Foundation

struct MovieDetailFlight {
    let id = UUID()
    let task: Task<MovieDetailSnapshot, Error>
    var waiters: Set<UUID>
}

extension LibraryRepository {
    func cachedMovieDetail(_ channel: Channel, connection: PlaylistConnection, generation: String) async throws -> MovieDetailSnapshot? {
        try await catalogStore().movieDetail(channel, connection: connection, generation: generation)
    }

    func movieDetail(_ channel: Channel, connection: PlaylistConnection, generation: String, refresh: Bool = false) async throws -> MovieDetailSnapshot {
        try Task.checkCancellation()
        let store = try? catalogStore()
        if !refresh, let cached = try? await store?.movieDetail(channel, connection: connection, generation: generation), cached.isFresh() { return cached }
        // JSON suffix keeps kind, row and generation distinct, including conflicting duplicate provider IDs.
        var request = try PlaylistIdentity.data(for: connection)
        request.append(try JSONEncoder().encode([channel.kind.rawValue, generation, String(channel.id), channel.provider?.id ?? ""]))
        let waiter = UUID()
        let flight: MovieDetailFlight
        if var existing = movieFlights[request] {
            existing.waiters.insert(waiter); movieFlights[request] = existing; flight = existing
        } else {
            let loader = movieLoader
            flight = MovieDetailFlight(task: Task {
                let data = try await MediaMetadata.validMoviePayload(loader(channel, connection))
                try Task.checkCancellation()
                if let store {
                    do { return try await store.saveMovieDetail(data, channel: channel, connection: connection, generation: generation) }
                    catch is CancellationError { throw CancellationError() }
                    catch { /* Keep valid network details usable when disposable storage is unavailable. */ }
                }
                return MovieDetailSnapshot(metadata: data, savedAt: Date())
            }, waiters: [waiter])
            movieFlights[request] = flight
        }
        let key = request
        defer { releaseMovie(key, id: flight.id, waiter: waiter) }
        return try await withTaskCancellationHandler {
            let result = try await flight.task.value
            try Task.checkCancellation()
            return result
        } onCancel: { Task { await self.releaseMovie(key, id: flight.id, waiter: waiter) } }
    }

    private func releaseMovie(_ key: Data, id: UUID, waiter: UUID) {
        guard var flight = movieFlights[key], flight.id == id else { return }
        flight.waiters.remove(waiter)
        if flight.waiters.isEmpty { flight.task.cancel(); movieFlights[key] = nil }
        else { movieFlights[key] = flight }
    }
}
