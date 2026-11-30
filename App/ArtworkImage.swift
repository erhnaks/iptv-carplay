import ImageIO
import SwiftUI

/// Bounded decoded-image reuse shared by logos, shelves and category grids.
/// Provider URLs are used verbatim; failures produce the same local placeholder.
actor ArtworkCache {
    static let shared = ArtworkCache()
    private let images = NSCache<NSString, UIImage>()
    private let failures = NSCache<NSString, NSDate>()
    private struct Flight {
        let id = UUID()
        let task: Task<UIImage, Error>
        var waiters: Set<UUID>
    }
    private var flights: [String: Flight] = [:]
    private struct Session {
        let value: URLSession
        var lastUsed: Date
    }
    private var sessions: [String: Session] = [:]
    private var needsDiskPruning = false
    private var retiredLegacyCache = false
    private let directory = URL.cachesDirectory.appending(path: "ArtworkScopes")

    init() {
        images.totalCostLimit = 64 * 1024 * 1024
        images.countLimit = 300
        failures.countLimit = 300
    }

    private func session(for scope: String) -> URLSession {
        if !retiredLegacyCache {
            retiredLegacyCache = true
            // Run disposal on this actor, never during shared-instance initialization on the UI thread.
            try? FileManager.default.removeItem(at: URL.cachesDirectory.appending(path: "Artwork"))
        }
        if var cached = sessions[scope] {
            cached.lastUsed = Date(); sessions[scope] = cached
            return cached.value
        }
        let folder = directory.appending(path: scope)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = URLCache(memoryCapacity: 5 * 1024 * 1024, diskCapacity: 42 * 1024 * 1024, directory: folder)
        configuration.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: configuration)
        sessions[scope] = Session(value: session, lastUsed: Date())
        needsDiskPruning = true
        pruneSessions(preserving: scope)
        return session
    }

    private func pruneSessions(preserving scope: String? = nil) {
        // Let active consumers finish; the final waiter performs deferred eviction.
        while sessions.count > 3 {
            guard let oldest = sessions.filter({ entry in
                entry.key != scope && !flights.keys.contains(where: { $0.hasPrefix(entry.key + ":") })
            }).min(by: { $0.value.lastUsed < $1.value.lastUsed }) else { break }
            oldest.value.value.finishTasksAndInvalidate()
            oldest.value.value.configuration.urlCache?.removeAllCachedResponses()
            sessions[oldest.key] = nil
            needsDiskPruning = true
        }
        guard needsDiskPruning else { return }
        needsDiskPruning = false
        try? ArtworkDiskCache.prune(directory: directory, protectedScopes: Set(sessions.keys))
    }

    func image(_ url: URL, pixels: Int, connection: PlaylistConnection) async throws -> UIImage {
        try Task.checkCancellation()
        let scope = try PlaylistIdentity.artworkScope(for: connection)
        let key = "\(scope):\(pixels):\(url.absoluteString)"
        if let image = images.object(forKey: key as NSString) { return image }
        if let until = failures.object(forKey: key as NSString), until.timeIntervalSinceNow > 0 {
            throw URLError(.cannotDecodeContentData)
        }
        let waiter = UUID()
        let flight: Flight
        if var existing = flights[key] {
            existing.waiters.insert(waiter); flights[key] = existing; flight = existing
        } else {
            let session = session(for: scope)
            flight = Flight(task: Task.detached(priority: .utility) {
                let (data, response) = try await session.data(from: url)
                try Task.checkCancellation()
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceShouldCacheImmediately: true,
                        kCGImageSourceThumbnailMaxPixelSize: pixels
                      ] as CFDictionary) else { throw URLError(.cannotDecodeContentData) }
                try Task.checkCancellation()
                return UIImage(cgImage: image)
            }, waiters: [waiter])
            flights[key] = flight
        }
        defer { release(key, flightID: flight.id, waiter: waiter) }
        return try await withTaskCancellationHandler {
            let image: UIImage
            do { image = try await flight.task.value }
            catch {
                if !Task.isCancelled, !(error is CancellationError), (error as? URLError)?.code != .cancelled {
                    failures.setObject(NSDate(timeIntervalSinceNow: 30), forKey: key as NSString)
                }
                throw error
            }
            try Task.checkCancellation()
            images.setObject(image, forKey: key as NSString, cost: image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0)
            return image
        } onCancel: {
            Task { await self.release(key, flightID: flight.id, waiter: waiter) }
        }
    }

    private func release(_ key: String, flightID: UUID, waiter: UUID) {
        guard var flight = flights[key], flight.id == flightID else { return }
        flight.waiters.remove(waiter)
        if flight.waiters.isEmpty { flight.task.cancel(); flights[key] = nil }
        else { flights[key] = flight }
        pruneSessions()
    }
}

struct ArtworkImage: View {
    let url: URL?
    let symbol: String
    let pixels: Int
    let connection: PlaylistConnection?
    var fills = true
    var fallbackURLs: [URL] = []
    /// Backdrop candidates fill; subsequent poster fallbacks keep their full proportions.
    var fillingFallbackCount = 0
    @State private var image: UIImage?
    @State private var selectedIndex = 0
    private struct Request: Equatable { let urls: [URL]; let pixels: Int; let connection: PlaylistConnection? }
    private var request: Request {
        var seen = Set<URL>()
        return Request(urls: ((url.map { [$0] } ?? []) + fallbackURLs).filter { seen.insert($0).inserted }, pixels: pixels, connection: connection)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(uiColor: .tertiarySystemGroupedBackground)
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: fills && selectedIndex <= fillingFallbackCount ? .fill : .fit)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else {
                    Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.clipped()
        }
        .accessibilityHidden(true)
        .task(id: request) {
            image = nil; selectedIndex = 0
            guard let connection else { return }
            for (index, candidate) in request.urls.enumerated() {
                do {
                    let value = try await ArtworkCache.shared.image(candidate, pixels: pixels, connection: connection)
                    guard !Task.isCancelled else { return }
                    selectedIndex = index; image = value; return
                } catch {
                    if Task.isCancelled { return }
                    // Ordered provider fallback only; errors never expose URLs or payloads.
                }
            }
        }
    }
}
