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
        var user = username, pass = password
        let output = components.queryItems?.first { $0.name == "output" }?.value
        // Explicit M3U mode always keeps its original URL. Only Xtream mode may
        // extract a pasted get.php/player_api.php credential query.
        if user.isEmpty && pass.isEmpty {
            user = components.queryItems?.first { $0.name == "username" }?.value ?? ""
            pass = components.queryItems?.first { $0.name == "password" }?.value ?? ""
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
        var suffix = id
        if let ext, !ext.isEmpty {
            let token = ext.hasPrefix(".") ? String(ext.dropFirst()) : ext
            guard !token.isEmpty, token.unicodeScalars.allSatisfy({
                CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_").contains($0)
            }) else { throw PlaylistError.providerResponse }
            suffix += "." + token
        }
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
        let auth = try ProviderPayload.object(authData).row
        try Self.validateAuthentication(auth)
        progress?(ImportProgress(stage: .downloading))
        let categoryAction: String, listAction: String
        switch kind {
        case .live: categoryAction = "get_live_categories"; listAction = "get_live_streams"
        case .movie: categoryAction = "get_vod_categories"; listAction = "get_vod_streams"
        case .series: categoryAction = "get_series_categories"; listAction = "get_series"
        }
        async let categoryPayload = RemoteLoader.fetch(XtreamURLBuilder.api(connection, action: categoryAction))
        async let streamPayload = RemoteLoader.fetch(XtreamURLBuilder.api(connection, action: listAction))
        let streams = try Self.streamRows(try await streamPayload.0, kind: kind)
        if streams.rows.isEmpty && !streams.complete { throw PlaylistError.providerResponse }
        let categories: ProviderRows
        do {
            let field = kind == .live ? "live_categories" : kind == .movie ? "vod_categories" : "series_categories"
            categories = try ProviderPayload.rows(try await categoryPayload.0, names: [field, "categories"])
        }
        catch is CancellationError { throw CancellationError() }
        catch { categories = ProviderRows(rows: [], warnings: 1) }
        try Task.checkCancellation()
        progress?(ImportProgress(stage: .reading))
        var result = try Self.catalog(streams: streams.rows, categories: categories.rows, connection: connection,
                                      kind: kind, output: Self.liveOutput(connection: connection, auth: auth),
                                      warnings: streams.warnings + categories.warnings,
                                      carPlayHLS: Self.advertisesHLS(connection: connection, auth: auth),
                                      declaredHLS: Self.declaredOutputs(connection: connection, auth: auth).first {
                                          XtreamURLBuilder.normalizeExtension($0) == "m3u8"
                                      }, streamOrders: streams.orders, categoryOrders: categories.orders,
                                      streamKeys: streams.sourceKeys, categoryKeys: categories.sourceKeys)
        result.complete = result.complete && streams.complete && categories.complete
        result.authenticatedAccount = Self.authenticatedAccount(auth)
        return result
    }

    static func streamRows(_ data: Data, kind: ContentKind) throws -> ProviderRows {
        let field = kind == .live ? "live_streams" : kind == .movie ? "vod_streams" : "series"
        return try ProviderPayload.rows(data, names: [field, "streams"])
    }

    static func validateAuthentication(_ auth: [String: Any]) throws {
        let user = ProviderFields.object(auth, "user_info", "userInfo")
        switch ProviderFields.value(user, "status")?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "expired": throw PlaylistError.expired
        case "disabled", "banned", "inactive": throw PlaylistError.disabled
        default: break
        }
        let flag = ProviderFields.candidates(user, ["auth"]).lazy
            .compactMap { ProviderFields.scalar($0.1, allowBoolean: true) }.first?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if ["false", "no"].contains(flag) || flag.range(of: #"^[+-]?0+(?:\.0+)?(?:[eE][+-]?\d+)?$"#, options: .regularExpression) != nil {
            throw PlaylistError.authentication
        }
    }

    /// A validated account may legitimately have no Live TV. Do not require
    /// downloading Movies/Series merely to admit a VOD-only connection.
    static func authenticatedAccount(_ auth: [String: Any]) -> Bool {
        do { try validateAuthentication(auth) } catch { return false }
        let user = ProviderFields.object(auth, "user_info", "userInfo")
        let flag = ProviderFields.candidates(user, ["auth"]).lazy
            .compactMap { ProviderFields.scalar($0.1, allowBoolean: true) }.first?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let status = ProviderFields.value(user, "status")?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["true", "yes"].contains(flag) || flag.range(of: #"^\+?0*1(?:\.0+)?$"#, options: .regularExpression) != nil
            || status == "active" || status == "enabled"
    }

    private static func declaredOutputs(connection: PlaylistConnection, auth: [String: Any]) -> [String] {
        let user = ProviderFields.object(auth, "user_info", "userInfo")
        let server = ProviderFields.object(auth, "server_info", "serverInfo")
        var result = connection.xtream?.output.map { [$0] } ?? []
        for (row, names) in [(user, ["allowed_output_formats", "allowed_formats"]), (server, ["live_container", "live_containers"])] {
            for (_, field) in ProviderFields.candidates(row, names) {
                if let array = field as? [Any] { result += array.compactMap { ProviderFields.scalar($0) } }
                else if let text = ProviderFields.scalar(field) {
                    result += text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
            }
        }
        return result
    }

    static func liveOutput(connection: PlaylistConnection, auth: [String: Any]) -> String? {
        declaredOutputs(connection: connection, auth: auth).first { ProviderFields.scalar($0) != nil }
    }

    static func advertisesHLS(connection: PlaylistConnection, auth: [String: Any]) -> Bool {
        declaredOutputs(connection: connection, auth: auth).contains { XtreamURLBuilder.normalizeExtension($0) == "m3u8" }
    }

    static func catalog(streams: [[String: Any]], categories: [[String: Any]], connection: PlaylistConnection,
                        kind: ContentKind, output: String?, warnings: Int = 0, carPlayHLS: Bool = false,
                        declaredHLS: String? = nil, streamOrders: [Int]? = nil, categoryOrders: [Int]? = nil,
                        streamKeys: [String]? = nil, categoryKeys: [String]? = nil) throws -> PlaylistImport {
        var issues = warnings, complete = true
        var provider: [LibraryCategory] = [], names: [String: String] = [:]
        var seenCategories = Set<String>(), seenStreams = Set<String>()
        for (position, row) in categories.enumerated() {
            if position.isMultiple(of: 256) { try Task.checkCancellation() }
            autoreleasepool {
                let order = categoryOrders?[position] ?? position
                let rawID = ProviderFields.value(row, "category_id", "categoryId", "id")
                let name = ProviderFields.value(row, "category_name", "categoryName", "name", "title")
                guard rawID != nil || name != nil else { issues += 1; complete = false; return }
                let contentID = rawID.map(CategoryOrganizer.providerID) ?? "provider-category:\(order)"
                let duplicate = !seenCategories.insert(contentID).inserted
                let id = duplicate ? "duplicate:\(contentID.utf8.count):\(contentID):\(order)" : contentID
                if duplicate { issues += 1 }
                provider.append(LibraryCategory(id: id, name: name, count: 0, contentID: contentID,
                    provider: ProviderRecord(id: rawID, order: order, sourceKey: categoryKeys?[position], metadata: ProviderFields.metadata(row))))
                if names[contentID] == nil { names[contentID] = name }
            }
        }
        var channels: [Channel] = []
        for (position, row) in streams.enumerated() {
            if position.isMultiple(of: 256) { try Task.checkCancellation() }
            autoreleasepool {
                let order = streamOrders?[position] ?? position
                let rawID = kind == .series ? ProviderFields.value(row, "series_id", "seriesId", "id")
                    : ProviderFields.value(row, "stream_id", "streamId", "id")
                let source = ProviderFields.source(row)
                let name = ProviderFields.value(row, "name", "title")
                guard rawID != nil || name != nil || source.raw != nil else { issues += 1; complete = false; return }
                if let rawID, !seenStreams.insert(rawID).inserted { issues += 1 }
                let rawCategories = ProviderFields.categoryIDs(row)
                let categoryIDs = rawCategories.map(CategoryOrganizer.providerID)
                let ext = ProviderFields.value(row, "container_extension", "containerExtension")
                var url = source.url, carPlayURL: URL?
                if kind != .series, source.raw == nil, let rawID {
                    url = try? XtreamURLBuilder.stream(connection, kind: kind, id: rawID, extension: ext ?? (kind == .live ? output : nil))
                    if kind == .live, carPlayHLS {
                        carPlayURL = try? XtreamURLBuilder.stream(connection, kind: .live, id: rawID, extension: declaredHLS ?? "m3u8")
                    }
                }
                if kind == .series { url = nil }
                if kind != .series && url == nil { issues += 1 }
                let group = categoryIDs.first.flatMap { names[$0] } ?? ProviderFields.value(row, "category_name", "categoryName", "group_title", "group")
                channels.append(Channel(id: order, name: name ?? "", group: group, url: url, kind: kind,
                    categoryID: categoryIDs.first, seriesID: kind == .series ? rawID : nil,
                    artworkURL: ProviderFields.value(row, "stream_icon", "cover", "cover_big", "poster", "image").flatMap { URL(string: $0) }.flatMap(httpArtworkURL),
                    carPlayURL: carPlayURL,
                    provider: ProviderRecord(id: rawID, categoryIDs: rawCategories, container: ext,
                                             originalURL: source.raw, order: order, sourceKey: streamKeys?[position], metadata: ProviderFields.metadata(row)),
                    categoryIDs: categoryIDs))
            }
        }
        if !streams.isEmpty && channels.isEmpty { throw PlaylistError.providerResponse }
        return PlaylistImport(channels: channels, warningCount: issues,
            categories: CategoryOrganizer.organize(channels, provider: provider), complete: complete)
    }

    func movieDetail(_ movie: Channel, connection: PlaylistConnection) async throws -> Data {
        guard connection.isXtream, movie.kind == .movie, let id = movie.provider?.id else { throw PlaylistError.providerResponse }
        let (data, _) = try await RemoteLoader.fetch(XtreamURLBuilder.api(connection, action: "get_vod_info", parameters: ["vod_id": id]))
        return try MediaMetadata.validMoviePayload(data)
    }

    func episodes(_ series: Channel, connection: PlaylistConnection) async throws -> [Channel] {
        try await episodeSnapshot(series, connection: connection).channels
    }

    func episodeSnapshot(_ series: Channel, connection: PlaylistConnection) async throws -> PlaylistImport {
        guard let id = series.seriesID else { throw PlaylistError.providerResponse }
        let (data, _) = try await RemoteLoader.fetch(XtreamURLBuilder.api(connection, action: "get_series_info", parameters: ["series_id": id]))
        return try Self.decodeEpisodeSnapshot(data, series: series, connection: connection)
    }

    static func decodeEpisodes(_ data: Data, series: Channel, connection: PlaylistConnection) throws -> [Channel] {
        try decodeEpisodeSnapshot(data, series: series, connection: connection).channels
    }

    static func decodeEpisodeSnapshot(_ data: Data, series: Channel, connection: PlaylistConnection) throws -> PlaylistImport {
        let response = try ProviderPayload.object(data)
        guard let (episodeKey, episodes) = ProviderFields.collection(response.row, names: ["episodes", "episodes_by_season"])
        else { throw PlaylistError.providerResponse }
        var grouped: [(String?, Any)] = []
        if let rows = episodes as? [Any] { grouped = [(nil, rows)] }
        else {
            var members = try ProviderPayload.members(data, path: response.path + [episodeKey])
            // An explicit seasons array is authoritative; otherwise preserve wire
            // encounter order. Object-key order is not invented numeric order.
            let seasons = ProviderFields.array(response.row, "seasons")
            if !seasons.isEmpty {
                var ordered: [(name: String, value: Any)] = []
                for season in seasons {
                    guard let row = season as? [String: Any],
                          let key = ProviderFields.value(row, "season_number", "season", "number") else { continue }
                    let matches = members.filter { $0.name == key }
                    ordered += matches; members.removeAll { $0.name == key }
                }
                members = ordered + members
            }
            grouped = members.map { ($0.name, $0.value) }
        }
        var result: [Channel] = [], issues = 0, order = 0
        for (season, payload) in grouped {
            guard let rows = payload as? [Any] else { issues += 1; continue }
            for raw in rows {
                defer { order += 1 }
                if order.isMultiple(of: 256) { try Task.checkCancellation() }
                autoreleasepool {
                    guard let row = raw as? [String: Any] else { issues += 1; return }
                    let id = ProviderFields.value(row, "id", "episode_id", "episodeId", "stream_id")
                    let title = ProviderFields.value(row, "title", "name")
                    let source = ProviderFields.source(row)
                    guard id != nil || title != nil || source.raw != nil else { issues += 1; return }
                    let ext = ProviderFields.value(row, "container_extension", "containerExtension")
                    let url = source.raw == nil ? id.flatMap { try? XtreamURLBuilder.stream(connection, kind: .series, id: $0, extension: ext) } : source.url
                    let info = ProviderFields.object(row, "info")
                    result.append(Channel(id: order, name: title ?? "", group: series.name, url: url, kind: .series,
                        artworkURL: ProviderFields.value(info, "movie_image", "thumbnail", "image", "cover").flatMap { URL(string: $0) }.flatMap(httpArtworkURL),
                        provider: ProviderRecord(id: id, container: ext, originalURL: source.raw, order: order,
                                                 season: ProviderFields.value(row, "season", "season_number") ?? season,
                                                 episode: ProviderFields.value(row, "episode_num", "episodeNumber", "episode"),
                                                 metadata: ProviderFields.metadata(row))))
                }
            }
        }
        // Episode rows already retain their full source values. Store the top-level info/seasons once.
        let detail = response.row.filter { !["episodes", "episodesbyseason"].contains(ProviderFields.key($0.key)) }
        return PlaylistImport(channels: result, warningCount: issues, complete: issues == 0,
                              detailMetadata: ProviderFields.metadata(detail))
    }
}
