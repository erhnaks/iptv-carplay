import Foundation

/// Presentation fields are explicitly allowed. Original provider data stays separate and encrypted.
struct MediaMetadata: Equatable, Sendable {
    struct Field: Equatable, Sendable {
        let label: String
        let value: String

        /// Display-only formatting. Retained provider values and rating scales
        /// remain unchanged; compound/non-numeric ratings stay as supplied.
        func displayValue(locale: Locale = .current) -> String {
            guard label == "Rating" else { return value }
            let numeric = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard numeric.range(of: "^[0-9]+(?:[.,][0-9]+)?$", options: .regularExpression) != nil,
                  let number = Decimal(string: numeric.replacingOccurrences(of: ",", with: "."),
                                       locale: Locale(identifier: "en_US_POSIX")), !number.isNaN else { return value }
            let formatter = NumberFormatter()
            formatter.locale = locale
            formatter.numberStyle = .decimal
            formatter.usesGroupingSeparator = false
            formatter.minimumFractionDigits = 1
            formatter.maximumFractionDigits = 1
            // Owner requested 4.85 → 4.8 rather than rounding upward.
            formatter.roundingMode = .down
            return formatter.string(from: NSDecimalNumber(decimal: number)) ?? value
        }
    }
    struct Season: Equatable, Sendable {
        let number: String?
        let name: String?
    }
    var title: String?
    var originalTitle: String?
    var plot: String?
    var fields: [Field] = []
    var backdrops: [URL] = []
    var posters: [URL] = []
    var seasons: [Season] = []

    static func resolve(channel: Channel, detail: Data? = nil, connection: PlaylistConnection? = nil) -> Self {
        let mapper = Mapper(connection: connection)
        let rows = mapper.rows(detail) + mapper.rows(channel.provider?.metadata)
        var result = Self()
        result.title = mapper.text(rows, ["name", "title"], allowZero: true) ?? mapper.clean(channel.name, allowZero: true)
        result.originalTitle = mapper.text(rows, ["original_title", "original_name", "o_name"], allowZero: true)
        result.plot = mapper.text(rows, ["plot", "overview", "description", "synopsis"])
        let definitions: [(String, [String])] = [
            ("Release date", ["releasedate", "release_date", "first_air_date", "year"]),
            ("Duration", ["duration", "runtime"]),
            ("Genre", ["genre", "genres"]), ("Cast", ["cast", "actors"]),
            ("Director", ["director", "directors"]), ("Rating", ["rating", "rating_5based", "imdb_rating"]),
            ("Country", ["country", "countries"]), ("Language", ["language", "languages"])
        ]
        for (label, aliases) in definitions {
            if let value = mapper.text(rows, aliases) { result.fields.append(Field(label: label, value: value)) }
        }
        if !result.fields.contains(where: { $0.label == "Duration" }),
           let seconds = mapper.text(rows, ["duration_secs", "duration_seconds"]),
           let number = Double(seconds), number.isFinite, number > 0, number < 31_536_000 {
            result.fields.append(Field(label: "Duration", value: Duration.seconds(number).formatted(.time(pattern: .hourMinuteSecond))))
        }
        for (label, names) in [("Video", ["video"]), ("Audio", ["audio"])] {
            let nested = rows.flatMap { row in ProviderFields.candidates(row, names).compactMap { $0.1 as? [String: Any] } }
            var values: [String] = []
            for aliases in [["codec_long_name", "codec_name", "codec"], ["resolution"], ["width"], ["height"], ["display_aspect_ratio"], ["sample_rate"], ["channel_layout", "channels"]] {
                if let value = mapper.text(nested, aliases), !values.contains(value) { values.append(value) }
            }
            if !values.isEmpty { result.fields.append(Field(label: label, value: values.joined(separator: " · "))) }
        }
        result.backdrops = mapper.artwork(rows, ["backdrop_path", "backdrop", "backdrops", "fanart"])
        result.posters = mapper.artwork(rows, ["cover_big", "movie_image", "cover", "stream_icon", "poster", "image", "thumbnail"])
        if let artwork = channel.artworkURL, !result.posters.contains(artwork) { result.posters.append(artwork) }
        if let root = mapper.object(detail) {
            result.seasons = ProviderFields.array(root, "seasons").compactMap { value in
                guard let row = value as? [String: Any] else { return nil }
                let number = mapper.text([row], ["season_number", "season", "number"], allowZero: true)
                let name = mapper.text([row], ["name", "title"])
                return number == nil && name == nil ? nil : Season(number: number, name: name)
            }
        }
        return result
    }

    static func safeText(_ raw: String?, connection: PlaylistConnection? = nil) -> String? {
        Mapper(connection: connection).clean(raw, allowZero: true)
    }

    /// A response containing only an error, empty objects, or malformed optional values is not a replacement.
    static func validMoviePayload(_ data: Data) throws -> Data {
        let root = try ProviderPayload.object(data).row
        let recognized = ProviderFields.candidates(root, ["info", "movie_info", "movie_data", "movieData", "vod_info"])
            .compactMap { $0.1 as? [String: Any] }
        guard !recognized.isEmpty else { throw PlaylistError.providerResponse }
        guard hasMeaningfulDetail(data) else { throw PlaylistError.providerResponse }
        return data
    }

    static func hasMeaningfulDetail(_ data: Data) -> Bool {
        let empty = Channel(id: 0, name: "", group: nil, url: nil, kind: .movie)
        let value = resolve(channel: empty, detail: data)
        return value.title != nil || value.originalTitle != nil || value.plot != nil || !value.fields.isEmpty
            || !value.backdrops.isEmpty || !value.posters.isEmpty || !value.seasons.isEmpty
    }

    private struct Mapper {
        let secrets: [String]
        init(connection: PlaylistConnection?) {
            var values = [connection?.xtream?.username, connection?.xtream?.password].compactMap { $0 }
            if let url = connection?.url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                values += [parts.user, parts.password].compactMap { $0 }
                let sensitive = Set(["username", "user", "password", "pass", "pwd", "token", "auth", "authkey", "accesstoken", "authtoken", "apikey", "key", "signature", "sig", "hdnea", "hdnts"])
                values += (parts.queryItems ?? []).filter { sensitive.contains(ProviderFields.key($0.name)) }.compactMap(\.value)
            }
            secrets = values.filter { !$0.isEmpty }
        }
        func object(_ data: Data?) -> [String: Any]? {
            guard let data else { return nil }
            return try? ProviderPayload.object(data).row
        }
        func rows(_ data: Data?) -> [[String: Any]] {
            guard let root = object(data) else { return [] }
            // Known metadata envelopes only; never recursively display arbitrary provider dictionaries.
            let info = ProviderFields.candidates(root, ["info", "movie_info", "series_info", "vod_info"])
                .compactMap { $0.1 as? [String: Any] }
            let movie = ProviderFields.candidates(root, ["movie_data", "movieData"]).compactMap { $0.1 as? [String: Any] }
            let attributes = ProviderFields.candidates(root, ["attributes"]).compactMap { $0.1 as? [String: Any] }
            return info + movie + [root] + attributes
        }
        func clean(_ raw: String?, allowZero: Bool = false) -> String? {
            guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty,
                  !["n/a", "na", "null", "none", "unknown", "undefined", "-"].contains(value.lowercased()),
                  (allowZero || !["0", "0.0"].contains(value)),
                  value.range(of: #"(?i)(?:[a-z][a-z0-9+.-]*://|(?:password|username|token|signature|authorization|api[_-]?key)\s*[:=])"#, options: .regularExpression) == nil else { return nil }
            for secret in secrets {
                if value == secret { return nil }
                if secret.count >= 4 { value = value.replacingOccurrences(of: secret, with: "•••") }
            }
            return value
        }
        func text(_ rows: [[String: Any]], _ names: [String], allowZero: Bool = false) -> String? {
            for row in rows {
                for (_, value) in ProviderFields.candidates(row, names) {
                    if let text = clean(ProviderFields.scalar(value), allowZero: allowZero) { return text }
                    if let list = value as? [Any] {
                        let values = list.compactMap { item -> String? in
                            if let row = item as? [String: Any] { return clean(ProviderFields.value(row, "name", "title")) }
                            return clean(ProviderFields.scalar(item))
                        }
                        if !values.isEmpty { return values.joined(separator: ", ") }
                    }
                }
            }
            return nil
        }
        func artwork(_ rows: [[String: Any]], _ names: [String]) -> [URL] {
            var result: [URL] = []
            for row in rows {
                for (_, value) in ProviderFields.candidates(row, names) {
                    let values = (value as? [Any]) ?? [value]
                    for value in values {
                        let raw = (value as? String) ?? (value as? [String: Any]).flatMap { ProviderFields.value($0, "url", "src") }
                        guard let raw, let url = URL(string: raw), let url = httpArtworkURL(url), !result.contains(url) else { continue }
                        result.append(url)
                    }
                }
            }
            return result
        }
    }
}

struct MovieDetailSnapshot: Sendable {
    let metadata: Data
    let savedAt: Date
    func isFresh(at now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(savedAt)
        return age >= 0 && age < 6 * 60 * 60
    }
}
