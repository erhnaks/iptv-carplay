import Foundation

struct Channel: Identifiable, Equatable, Codable, Sendable {
    let id: Int
    let name: String
    let group: String?
    let url: URL?
    let kind: ContentKind
    let categoryID: String?
    let seriesID: String?
    let artworkURL: URL?
    let provider: ProviderRecord?
    let categoryIDs: [String]

    init(id: Int, name: String, group: String?, url: URL?, kind: ContentKind = .live,
         categoryID: String? = nil, seriesID: String? = nil, artworkURL: URL? = nil,
         provider: ProviderRecord? = nil, categoryIDs: [String]? = nil) {
        self.id = id; self.name = name; self.group = group; self.url = url
        self.kind = kind; self.categoryID = categoryID; self.seriesID = seriesID; self.artworkURL = artworkURL
        self.provider = provider
        self.categoryIDs = categoryIDs ?? categoryID.map { [$0] } ?? []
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
    var complete = true
    var headerAttributes: [String: String] = [:]
    var authenticatedAccount = false
    var detailMetadata: Data? = nil

    /// Never promote a partial/empty response over a populated section, in
    /// memory or persistent storage. An empty new connection needs explicit account
    /// validation so legitimate VOD-only accounts can reach Movies/Series.
    func validateReplacement(previousCount: Int, savingConnection: Bool, replacingSavedConnection: Bool = false) throws {
        if (!complete && (previousCount > 0 || replacingSavedConnection)) ||
            (channels.isEmpty && (previousCount > 0 || (savingConnection && (!complete || !authenticatedAccount)))) {
            throw PlaylistError.providerResponse
        }
    }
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
                let channel = channel(entry, id: channels.count)
                if channel.url == nil { skipped += 1 }
                channels.append(channel)
            }
            guard !result.isHLSManifest else { throw PlaylistError.hlsManifest }
            guard !channels.isEmpty else { throw PlaylistError.noChannels }
            return PlaylistImport(channels: channels, warningCount: result.warningCounts.values.reduce(0, +) + skipped,
                                  categories: CategoryOrganizer.organize(channels),
                                  complete: complete(result.warningCounts, unannotated: result.unannotatedEntryCount),
                                  headerAttributes: result.headerAttributes)
        } catch M3UFileParseError.invalidUTF8 { throw PlaylistError.invalidEncoding }
    }

    // In-memory entry point for focused parser tests. Production uses the file path.
    static func parse(_ data: Data, baseURL: URL) throws -> PlaylistImport {
        guard let text = String(data: data, encoding: .utf8) else { throw PlaylistError.invalidEncoding }
        let result = M3UParser.parse(text, baseURL: baseURL)
        guard !result.isHLSManifest else { throw PlaylistError.hlsManifest }
        var channels: [Channel] = [], skipped = 0
        for entry in result.entries {
            let channel = channel(entry, id: channels.count)
            if channel.url == nil { skipped += 1 }
            channels.append(channel)
        }
        guard !channels.isEmpty else { throw PlaylistError.noChannels }
        return PlaylistImport(channels: channels, warningCount: result.warningCounts.values.reduce(0, +) + skipped,
                              categories: CategoryOrganizer.organize(channels),
                              complete: complete(result.warningCounts, unannotated: result.unannotatedEntryCount),
                              headerAttributes: result.headerAttributes)
    }

    private static func complete(_ counts: [M3UParseWarningReason: Int], unannotated: Int) -> Bool {
        counts.allSatisfy { reason, count in
            // Malformed optional EXTINF does not invalidate retained absolute
            // URLs. Only discarded URL records make the response incomplete.
            reason != .invalidURL && (reason != .orphanURL || count == unannotated)
        }
    }

    private static func channel(_ entry: M3UEntry, id: Int) -> Channel {
        var metadata: [String: Any] = ["title": entry.title, "attributes": entry.attributes]
        if let duration = entry.duration, duration.isFinite { metadata["duration"] = duration }
        return Channel(id: id, name: entry.title.isEmpty ? (entry.tvgName ?? "") : entry.title,
                       group: entry.groupTitle, url: ProviderFields.mediaURL(entry.streamURL.absoluteString),
                       kind: ContentKind.classify(entry), categoryID: CategoryOrganizer.m3uID(entry.groupTitle),
                       artworkURL: entry.tvgLogo.flatMap { URL(string: $0, relativeTo: entry.streamURL)?.absoluteURL }.flatMap(httpArtworkURL),
                       provider: ProviderRecord(id: entry.tvgID, categoryIDs: entry.groupTitle.map { [$0] } ?? [],
                                                originalURL: entry.originalURL, order: id,
                                                metadata: ProviderFields.metadata(metadata)))
    }
}

enum RemoteLoader {
    static func fetch(_ url: URL) async throws -> (Data, URL) {
        try await withFile(url) { file, finalURL in
            (try Data(contentsOf: file, options: .mappedIfSafe), finalURL)
        }
    }

    static func withFile<Result: Sendable>(_ url: URL, progress: ImportProgressHandler? = nil,
                                           maximumBytes: Int64? = nil,
                                           accept: String = "application/json, application/x-mpegURL, audio/x-mpegurl, text/plain",
                                           process: (URL, URL) throws -> Result) async throws -> Result {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        if maximumBytes != nil { config.timeoutIntervalForResource = 180 }
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        do {
            let (file, response) = try await session.download(for: request, delegate: NetworkDelegate(progress: progress, maximumBytes: maximumBytes))
            defer { try? FileManager.default.removeItem(at: file) }
            try Task.checkCancellation()
            if let http = response as? HTTPURLResponse, [401, 403].contains(http.statusCode) { throw PlaylistError.authentication }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let finalURL = response.url,
                  ["http", "https"].contains(finalURL.scheme?.lowercased() ?? "") else { throw PlaylistError.network }
            if let maximumBytes, (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > maximumBytes { throw PlaylistError.network }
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
    private let maximumBytes: Int64?
    init(progress: ImportProgressHandler?, maximumBytes: Int64?) { self.progress = progress; self.maximumBytes = maximumBytes }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if let maximumBytes, totalBytesWritten > maximumBytes || totalBytesExpectedToWrite > maximumBytes { downloadTask.cancel(); return }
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
