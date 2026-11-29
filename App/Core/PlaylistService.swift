import Foundation

struct Channel: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let group: String?
    let url: URL?
    let kind: ContentKind
    let categoryID: String?
    let seriesID: String?
    let artworkURL: URL?
    /// An explicitly advertised provider HLS alternative, never guessed from a suffix.
    let carPlayURL: URL?

    init(id: Int, name: String, group: String?, url: URL?, kind: ContentKind = .live,
         categoryID: String? = nil, seriesID: String? = nil, artworkURL: URL? = nil, carPlayURL: URL? = nil) {
        self.id = id; self.name = name; self.group = group; self.url = url
        self.kind = kind; self.categoryID = categoryID; self.seriesID = seriesID; self.artworkURL = artworkURL
        self.carPlayURL = carPlayURL
    }
}

struct PlaylistConnection: Codable, Equatable, Sendable {
    let url: URL
    var xtream: XtreamLogin? = nil
    var name: String? = nil
    var displayName: String { url.host ?? "" }
    var playlistName: String { name ?? displayName }
    var isXtream: Bool { xtream != nil }
}

struct ImportProgress: Sendable {
    enum Stage: Int, CaseIterable, Sendable {
        case connecting, downloading, reading, organizing, saving, complete
    }
    var stage: Stage
    var receivedBytes: Int64 = 0
    var expectedBytes: Int64? = nil
}

typealias ImportProgressHandler = @Sendable (ImportProgress) -> Void

enum PlaylistError: Error, Equatable {
    case invalidURL, network, invalidEncoding, noChannels, hlsManifest
    case missingCredentials, authentication, expired, disabled, providerResponse
}

struct PlaylistImport: Sendable {
    let channels: [Channel]
    let warningCount: Int
    var categories: [LibraryCategory] = []
}

actor PlaylistService {
    static func connection(from input: String) throws -> PlaylistConnection {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty,
              url.fragment == nil else { throw PlaylistError.invalidURL }
        return PlaylistConnection(url: url)
    }

    func load(_ connection: PlaylistConnection, kind: ContentKind = .live,
              progress: ImportProgressHandler? = nil) async throws -> PlaylistImport {
        progress?(ImportProgress(stage: .connecting))
        if connection.isXtream { return try await XtreamService().load(connection, kind: kind, progress: progress) }
        // Use the reference parser's file/entry API. The download stays on disk;
        // no full playlist Data/String/entry-array copies and no import size caps.
        progress?(ImportProgress(stage: .downloading))
        return try await RemoteLoader.withFile(connection.url, progress: progress) { file, baseURL in
            progress?(ImportProgress(stage: .reading))
            return try Self.parse(contentsOf: file, baseURL: baseURL)
        }
    }

    func episodes(_ series: Channel, connection: PlaylistConnection) async throws -> [Channel] {
        try await XtreamService().episodes(series, connection: connection)
    }

    static func parse(contentsOf file: URL, baseURL: URL) throws -> PlaylistImport {
        var channels: [Channel] = [], skipped = 0
        do {
            let result = try M3UParser.parse(contentsOf: file, baseURL: baseURL) { entry in
                if let channel = channel(entry, id: channels.count) { channels.append(channel) }
                else { skipped += 1 }
            }
            guard !result.isHLSManifest else { throw PlaylistError.hlsManifest }
            guard !channels.isEmpty else { throw PlaylistError.noChannels }
            return PlaylistImport(channels: channels, warningCount: result.warningCounts.values.reduce(0, +) + skipped,
                                  categories: CategoryOrganizer.organize(channels))
        } catch M3UFileParseError.invalidUTF8 { throw PlaylistError.invalidEncoding }
    }

    // In-memory entry point for focused parser tests. Production uses the file path.
    static func parse(_ data: Data, baseURL: URL) throws -> PlaylistImport {
        guard let text = String(data: data, encoding: .utf8) else { throw PlaylistError.invalidEncoding }
        let result = M3UParser.parse(text, baseURL: baseURL)
        guard !result.isHLSManifest else { throw PlaylistError.hlsManifest }
        var channels: [Channel] = [], skipped = 0
        for entry in result.entries {
            if let channel = channel(entry, id: channels.count) { channels.append(channel) }
            else { skipped += 1 }
        }
        guard !channels.isEmpty else { throw PlaylistError.noChannels }
        return PlaylistImport(channels: channels, warningCount: result.warningCounts.values.reduce(0, +) + skipped,
                              categories: CategoryOrganizer.organize(channels))
    }

    private static func channel(_ entry: M3UEntry, id: Int) -> Channel? {
        guard ["http", "https", "rtsp", "rtmp", "rtp", "udp"].contains(entry.streamURL.scheme?.lowercased() ?? ""),
              entry.streamURL.host != nil else { return nil }
        return Channel(id: id, name: entry.title.isEmpty ? (entry.tvgName ?? entry.streamURL.host ?? "") : entry.title,
                       group: CategoryOrganizer.clean(entry.groupTitle), url: entry.streamURL,
                       kind: ContentKind.classify(entry), categoryID: CategoryOrganizer.m3uID(entry.groupTitle),
                       artworkURL: entry.tvgLogo.flatMap { URL(string: $0, relativeTo: entry.streamURL)?.absoluteURL }.flatMap(httpArtworkURL))
    }
}

enum RemoteLoader {
    static func fetch(_ url: URL) async throws -> (Data, URL) {
        try await withFile(url) { file, finalURL in
            (try Data(contentsOf: file, options: .mappedIfSafe), finalURL)
        }
    }

    static func withFile<Result: Sendable>(_ url: URL, progress: ImportProgressHandler? = nil,
                                           process: (URL, URL) throws -> Result) async throws -> Result {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("application/json, application/x-mpegURL, audio/x-mpegurl, text/plain", forHTTPHeaderField: "Accept")
        do {
            let (file, response) = try await session.download(for: request, delegate: NetworkDelegate(progress: progress))
            defer { try? FileManager.default.removeItem(at: file) }
            try Task.checkCancellation()
            if let http = response as? HTTPURLResponse, [401, 403].contains(http.statusCode) { throw PlaylistError.authentication }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let finalURL = response.url,
                  ["http", "https"].contains(finalURL.scheme?.lowercased() ?? "") else { throw PlaylistError.network }
            return try process(file, finalURL)
        } catch is CancellationError { throw CancellationError() }
        catch let error as PlaylistError { throw error }
        catch {
            if Task.isCancelled { throw CancellationError() }
            throw PlaylistError.network
        }
    }
}

private final class NetworkDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress: ImportProgressHandler?
    init(progress: ImportProgressHandler?) { self.progress = progress }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress?(ImportProgress(stage: .downloading, receivedBytes: totalBytesWritten,
                                 expectedBytes: totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil))
    }
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(["http", "https"].contains(request.url?.scheme?.lowercased() ?? "") ? request : nil)
    }
}

// Artwork uses network URLs only; local files and custom URL handlers are excluded.
func httpArtworkURL(_ url: URL) -> URL? {
    ["https", "http"].contains(url.scheme?.lowercased() ?? "") && url.host != nil ? url : nil
}
