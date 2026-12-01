import Foundation

/// Follows NextGen EPGSourcePlanner: an explicit M3U guide wins. Xtream uses
/// its documented xmltv.php endpoint; never derive a guide from a media URL.
enum EPGSource {
    static func url(connection: PlaylistConnection, headers: [String: String]) -> URL? {
        for key in ["url-tvg", "x-tvg-url", "tvg-url"] {
            for name in headers.keys.sorted() where name.caseInsensitiveCompare(key) == .orderedSame {
                let raw = headers[name]!.trimmingCharacters(in: .whitespacesAndNewlines)
                if let url = URL(string: raw), httpArtworkURL(url) != nil { return url }
            }
        }
        guard let login = connection.xtream,
              var components = URLComponents(url: connection.url.appendingPathComponent("xmltv.php"), resolvingAgainstBaseURL: false) else { return nil }
        components.percentEncodedQuery = [("username", login.username), ("password", login.password)]
            .map { encode($0.0) + "=" + encode($0.1) }.joined(separator: "&")
        return components.url
    }

    private static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"))!
    }

    static func candidate(_ channel: Channel, xtream: Bool) -> EPGPlaylistChannelCandidate {
        let row = channel.provider?.metadata.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let attributes = ProviderFields.object(row, "attributes")
        let id = xtream ? ProviderFields.value(row, "epg_channel_id", "epgChannelId", "tvg_id", "tvg-id")
            : ProviderFields.value(attributes, "tvg-id", "tvg_id", "tvgid") ?? channel.provider?.id
        return EPGPlaylistChannelCandidate(itemIndex: channel.id, tvgID: id,
            tvgName: ProviderFields.value(attributes, "tvg-name", "tvg_name", "tvgname"), title: channel.name)
    }
}
