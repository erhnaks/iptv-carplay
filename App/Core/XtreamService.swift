// Focused adaptation of app-owned Xtream URL, API, category, and episode logic
// from reference commit 05c4239f0aab540008c63157cb35f6131a67db9d.
import Foundation

struct XtreamLogin: Codable, Equatable, Sendable {
    let username: String
    let password: String
    var output: String? = nil
}

enum XtreamURLBuilder {
    static func connection(server: String, username: String, password: String) throws -> PlaylistConnection {
        let raw = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: raw),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              components.host?.isEmpty == false, components.user == nil, components.password == nil,
              components.port.map({ (1...65535).contains($0) }) ?? true else { throw PlaylistError.invalidURL }
        var user = username, pass = password, output: String?
        // Explicit M3U mode always keeps its original URL. Only Xtream mode may
        // extract a pasted get.php/player_api.php credential query.
        if user.isEmpty && pass.isEmpty {
            user = components.queryItems?.first { $0.name == "username" }?.value ?? ""
            pass = components.queryItems?.first { $0.name == "password" }?.value ?? ""
            output = normalizeExtension(components.queryItems?.first { $0.name == "output" }?.value)
        }
        guard !user.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !pass.isEmpty else { throw PlaylistError.missingCredentials }
        var parts = components.path.split(separator: "/").map(String.init)
        let endpoints = ["get.php", "player_api.php", "player.php", "xmltv.php", "index.php"]
        if let index = parts.firstIndex(where: { endpoints.contains($0.lowercased()) }) { parts.removeSubrange(index...) }
        components.path = parts.isEmpty ? "" : "/" + parts.joined(separator: "/")
        components.query = nil; components.fragment = nil
        guard let url = components.url else { throw PlaylistError.invalidURL }
        return PlaylistConnection(url: url, xtream: XtreamLogin(username: user, password: pass, output: output))
    }

    static func api(_ connection: PlaylistConnection, action: String? = nil, parameters: [String: String] = [:]) throws -> URL {
        guard let login = connection.xtream else { throw PlaylistError.missingCredentials }
        var components = URLComponents(url: connection.url.appendingPathComponent("player_api.php"), resolvingAgainstBaseURL: false)!
        var values = [("username", login.username), ("password", login.password)]
        if let action { values.append(("action", action)) }
        values += parameters.keys.sorted().map { ($0, parameters[$0]!) }
        // Encode '+' too: form-style PHP decoders otherwise turn it into space.
        components.percentEncodedQuery = values.map { encode($0.0) + "=" + encode($0.1) }.joined(separator: "&")
        guard let url = components.url else { throw PlaylistError.invalidURL }
        return url
    }

    static func stream(_ connection: PlaylistConnection, kind: ContentKind, id: String, extension ext: String?) throws -> URL {
        guard let login = connection.xtream, !id.isEmpty else { throw PlaylistError.providerResponse }
        let suffix = normalizeExtension(ext).map { id + "." + $0 } ?? id
        var components = URLComponents(url: connection.url, resolvingAgainstBaseURL: false)!
        let prefix = components.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.percentEncodedPath = "/" + ([prefix].filter { !$0.isEmpty } + [kind.rawValue, login.username, login.password, suffix].map(encode)).joined(separator: "/")
        guard let url = components.url else { throw PlaylistError.invalidURL }
        return url
    }

    static func normalizeExtension(_ value: String?) -> String? {
        guard let value else { return nil }
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        return !cleaned.isEmpty && cleaned.range(of: "^[a-z0-9]+$", options: .regularExpression) != nil ? cleaned : nil
    }

    private static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"))!
    }
}

struct XtreamService: Sendable {
    func load(_ connection: PlaylistConnection, kind: ContentKind,
              progress: ImportProgressHandler? = nil) async throws -> PlaylistImport {
        let (authData, _) = try await RemoteLoader.fetch(XtreamURLBuilder.api(connection))
        let auth = try Self.object(authData)
        try Self.validateAuthentication(auth)
        progress?(ImportProgress(stage: .downloading))
        let output = Self.liveOutput(connection: connection, auth: auth)
        let categoryAction: String, listAction: String
        switch kind {
        case .live: categoryAction = "get_live_categories"; listAction = "get_live_streams"
        case .movie: categoryAction = "get_vod_categories"; listAction = "get_vod_streams"
        case .series: categoryAction = "get_series_categories"; listAction = "get_series"
        }
        async let categoryPayload = RemoteLoader.fetch(XtreamURLBuilder.api(connection, action: categoryAction))
        async let streamPayload = RemoteLoader.fetch(XtreamURLBuilder.api(connection, action: listAction))
        let streams = try Self.list(try await streamPayload.0)
        var warnings = 0
        let rawCategories: [[String: Any]]
        do { rawCategories = try Self.list(try await categoryPayload.0) }
        catch is CancellationError { throw CancellationError() }
        catch { rawCategories = []; warnings += 1 }
        try Task.checkCancellation()
        progress?(ImportProgress(stage: .reading))
        return try Self.catalog(streams: streams, categories: rawCategories, connection: connection,
                                kind: kind, output: output, warnings: warnings,
                                carPlayHLS: Self.advertisesHLS(connection: connection, auth: auth))
    }

    static func validateAuthentication(_ auth: [String: Any]) throws {
        let user = auth["user_info"] as? [String: Any] ?? [:]
        switch scalar(user["status"])?.lowercased() {
        case "expired": throw PlaylistError.expired
        case "disabled", "banned", "inactive": throw PlaylistError.disabled
        default: break
        }
        if ["0", "false", "no"].contains(scalar(user["auth"])?.lowercased() ?? "") { throw PlaylistError.authentication }
    }

    static func liveOutput(connection: PlaylistConnection, auth: [String: Any]) -> String? {
        if let explicit = XtreamURLBuilder.normalizeExtension(connection.xtream?.output) { return explicit }
        let user = auth["user_info"] as? [String: Any] ?? [:]
        let server = auth["server_info"] as? [String: Any] ?? [:]
        let declared = stringList(user["allowed_output_formats"] ?? user["allowed_formats"])
            + stringList(server["live_container"] ?? server["live_containers"])
        let formats = declared.compactMap(XtreamURLBuilder.normalizeExtension)
        return ["ts", "m3u8"].first(where: formats.contains) ?? formats.first
    }

    static func advertisesHLS(connection: PlaylistConnection, auth: [String: Any]) -> Bool {
        if XtreamURLBuilder.normalizeExtension(connection.xtream?.output) == "m3u8" { return true }
        let user = auth["user_info"] as? [String: Any] ?? [:]
        let server = auth["server_info"] as? [String: Any] ?? [:]
        let declared = stringList(user["allowed_output_formats"] ?? user["allowed_formats"])
            + stringList(server["live_container"] ?? server["live_containers"])
        return declared.compactMap(XtreamURLBuilder.normalizeExtension).contains("m3u8")
    }

    static func catalog(streams: [[String: Any]], categories: [[String: Any]], connection: PlaylistConnection,
                        kind: ContentKind, output: String?, warnings: Int = 0, carPlayHLS: Bool = false) throws -> PlaylistImport {
        var issues = warnings, seenCategories = Set<String>(), seenStreams = Set<String>()
        var provider: [(id: String, name: String)] = [], names: [String: String] = [:]
        for category in categories {
            guard let rawID = value(category, "category_id", "categoryId", "id") else { issues += 1; continue }
            let id = "provider:" + rawID
            guard seenCategories.insert(id).inserted else { issues += 1; continue }
            let name = value(category, "category_name", "categoryName", "name", "title") ?? rawID
            provider.append((id, name)); names[id] = name
        }
        var channels: [Channel] = []
        for stream in streams {
            let rawID = kind == .series ? value(stream, "series_id", "seriesId", "id") : value(stream, "stream_id", "streamId", "id")
            guard let rawID, seenStreams.insert(rawID).inserted else { issues += 1; continue }
            let categoryID = value(stream, "category_id", "categoryId").map { "provider:" + $0 }
            let group = categoryID.map { names[$0] ?? String($0.dropFirst("provider:".count)) }
            let name = value(stream, "name", "title") ?? rawID
            let url: URL?
            var carPlayURL: URL?
            if kind == .series { url = nil }
            else {
                let direct = value(stream, "direct_source", "directSource").flatMap(httpURL)
                url = try direct ?? XtreamURLBuilder.stream(connection, kind: kind, id: rawID,
                                                            extension: value(stream, "container_extension", "containerExtension") ?? (kind == .live ? output : nil))
                if kind == .live, direct == nil, carPlayHLS {
                    carPlayURL = try XtreamURLBuilder.stream(connection, kind: .live, id: rawID, extension: "m3u8")
                }
            }
            channels.append(Channel(id: channels.count, name: name, group: group, url: url, kind: kind,
                                    categoryID: categoryID, seriesID: kind == .series ? rawID : nil,
                                    artworkURL: value(stream, "stream_icon", "cover", "cover_big").flatMap(httpURL), carPlayURL: carPlayURL))
        }
        if !streams.isEmpty && channels.isEmpty { throw PlaylistError.providerResponse }
        return PlaylistImport(channels: channels, warningCount: issues,
                              categories: CategoryOrganizer.organize(channels, provider: provider))
    }

    func episodes(_ series: Channel, connection: PlaylistConnection) async throws -> [Channel] {
        guard let id = series.seriesID else { throw PlaylistError.providerResponse }
        let (data, _) = try await RemoteLoader.fetch(XtreamURLBuilder.api(connection, action: "get_series_info", parameters: ["series_id": id]))
        return try Self.decodeEpisodes(data, series: series, connection: connection)
    }

    static func decodeEpisodes(_ data: Data, series: Channel, connection: PlaylistConnection) throws -> [Channel] {
        let response = try object(data)
        var grouped: [(String, [[String: Any]])] = []
        if let seasons = response["episodes"] as? [String: Any] {
            for key in seasons.keys.sorted(by: {
                let a = Int($0) ?? Int.max, b = Int($1) ?? Int.max
                return a == b ? $0 < $1 : a < b
            }) {
                guard let rows = seasons[key] as? [[String: Any]] else { throw PlaylistError.providerResponse }
                grouped.append((key, rows))
            }
        } else if let rows = response["episodes"] as? [[String: Any]] { grouped = [("0", rows)] }
        else { throw PlaylistError.providerResponse }
        var result: [Channel] = [], seen = Set<String>()
        for (season, rows) in grouped {
            let sorted = rows.enumerated().sorted {
                let a = Int(value($0.element, "episode_num", "episodeNumber", "episode") ?? "") ?? $0.offset + 1
                let b = Int(value($1.element, "episode_num", "episodeNumber", "episode") ?? "") ?? $1.offset + 1
                return a == b ? $0.offset < $1.offset : a < b
            }
            for (index, row) in sorted {
                guard let id = value(row, "id", "episode_id"), seen.insert(id).inserted else { continue }
                let number = Int(value(row, "episode_num", "episodeNumber", "episode") ?? "") ?? index + 1
                let prefix = String(format: "S%02dE%02d", Int(season) ?? 0, number)
                let title = value(row, "title", "name") ?? series.name
                let url = try XtreamURLBuilder.stream(connection, kind: .series, id: id, extension: value(row, "container_extension", "containerExtension"))
                result.append(Channel(id: result.count, name: "\(prefix) · \(title)", group: series.name, url: url, kind: .series))
            }
        }
        return result
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw PlaylistError.providerResponse }
        return object
    }

    private static func list(_ data: Data) throws -> [[String: Any]] {
        guard let value = try? JSONSerialization.jsonObject(with: data) else { throw PlaylistError.providerResponse }
        if let rows = value as? [[String: Any]] { return rows }
        if let object = value as? [String: Any], object.isEmpty { return [] }
        throw PlaylistError.providerResponse
    }

    private static func scalar(_ value: Any?) -> String? {
        if let text = value as? String { return CategoryOrganizer.clean(text) }
        if let number = value as? NSNumber {
            let double = number.doubleValue
            guard double.isFinite else { return nil }
            return Int(exactly: double).map(String.init) ?? number.stringValue
        }
        return nil
    }
    private static func value(_ row: [String: Any], _ keys: String...) -> String? {
        keys.lazy.compactMap { scalar(row[$0]) }.first
    }
    private static func stringList(_ value: Any?) -> [String] {
        if let array = value as? [Any] { return array.compactMap(scalar) }
        return scalar(value)?.split(separator: ",").map(String.init) ?? []
    }
    private static func httpURL(_ value: String) -> URL? {
        guard let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return nil }
        return url
    }
}
