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
    private let session: URLSession

    init() {
        images.totalCostLimit = 64 * 1024 * 1024
        images.countLimit = 300
        failures.countLimit = 300
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 16 * 1024 * 1024, diskCapacity: 128 * 1024 * 1024,
                                         directory: URL.cachesDirectory.appending(path: "Artwork"))
        configuration.timeoutIntervalForRequest = 30
        session = URLSession(configuration: configuration)
    }

    func image(_ url: URL, pixels: Int) async throws -> UIImage {
        try Task.checkCancellation()
        let key = "\(pixels):\(url.absoluteString)"
        if let image = images.object(forKey: key as NSString) { return image }
        if let until = failures.object(forKey: key as NSString), until.timeIntervalSinceNow > 0 {
            throw URLError(.cannotDecodeContentData)
        }
        let waiter = UUID()
        let flight: Flight
        if var existing = flights[key] {
            existing.waiters.insert(waiter); flights[key] = existing; flight = existing
        } else {
            let session = session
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
    }
}

struct ArtworkImage: View {
    let url: URL?
    let symbol: String
    let pixels: Int
    var fills = true
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(uiColor: .tertiarySystemGroupedBackground)
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: fills ? .fill : .fit)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else {
                    Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.clipped()
        }
        .accessibilityHidden(true)
        .task(id: url) {
            image = nil
            guard let url else { return }
            do {
                let value = try await ArtworkCache.shared.image(url, pixels: pixels)
                guard !Task.isCancelled else { return }
                image = value
            } catch { /* Never expose signed artwork URLs or provider errors. */ }
        }
    }
}
