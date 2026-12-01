import Foundation

/// Temporary form values only. Saved credentials remain owned by ConnectionStore.
struct PlaylistSetupDraft {
    enum Source: String, CaseIterable {
        case xtream, m3u
        var title: String { self == .m3u ? "M3U" : "Xtream" }
    }

    var source = Source.xtream
    var name = ""
    var input = ""
    var username = ""
    var password = ""

    init(connection: PlaylistConnection? = nil) {
        guard let connection else { return }
        source = connection.isXtream ? .xtream : .m3u
        name = connection.playlistName
        input = connection.url.absoluteString
        username = connection.xtream?.username ?? ""
        password = connection.xtream?.password ?? ""
    }

    func xtreamConnection(editing original: PlaylistConnection?) throws -> PlaylistConnection {
        var result = try XtreamURLBuilder.connection(server: input, username: username, password: password)
        if let original, let login = original.xtream {
            // The form has no output-format control. Do not drop the saved declaration.
            if result.xtream?.output == nil { result.xtream?.output = login.output }
            if input == original.url.absoluteString {
                result = PlaylistConnection(url: original.url, xtream: result.xtream)
            }
        }
        return result
    }
}
