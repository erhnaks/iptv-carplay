import Foundation

/// Follow the provider's own HTTP redirects with Apple's networking stack.
/// libVLC may fail DNS where URLSession succeeds (for example via system proxy
/// configuration). The returned URL is used unchanged, including its query.
enum BridgeSourceResolver {
    enum Failure: Error { case unsupportedURL, httpStatus(Int) }
    struct Result: Sendable {
        let url: URL
        let status: Int
    }

    static func resolve(_ url: URL) async throws -> Result {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { throw Failure.unsupportedURL }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.urlCredentialStorage = nil; config.urlCache = nil
        config.timeoutIntervalForRequest = 8; config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        // Do not download the stream. Receiving headers is sufficient to obtain
        // the final URL; cancel this probe before VLC opens its connection.
        let (_, response) = try await session.bytes(for: request)
        try Task.checkCancellation()
        guard let response = response as? HTTPURLResponse,
              let final = response.url,
              ["http", "https"].contains(final.scheme?.lowercased() ?? "") else { throw Failure.unsupportedURL }
        guard (200...299).contains(response.statusCode) else { throw Failure.httpStatus(response.statusCode) }
        return Result(url: final, status: response.statusCode)
    }
}
