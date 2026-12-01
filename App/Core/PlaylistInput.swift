import Foundation

/// Focused adaptation of NextGen's PlaylistInputClassifier and
/// PlaylistImportService.offersXtreamChoice in the native reference project.
/// Detection is syntactic: the provider API is contacted only after consent.
struct PlaylistInput: Sendable {
    let m3u: PlaylistConnection
    let suggestedXtream: PlaylistConnection?

    init(_ input: String) throws {
        m3u = try PlaylistService.connection(from: input)
        let components = URLComponents(url: m3u.url, resolvingAgainstBaseURL: false)
        let items = components?.queryItems ?? []
        let user = items.first { $0.name == "username" }?.value ?? ""
        let password = items.first { $0.name == "password" }?.value ?? ""
        if !user.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            suggestedXtream = try? XtreamURLBuilder.connection(server: input, username: "", password: "")
        } else { suggestedXtream = nil }
    }
}
