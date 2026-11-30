import CryptoKit
import Foundation

/// Display names are presentation only; credentials, mode, output and exact URLs define scope.
enum PlaylistIdentity {
    static func data(for connection: PlaylistConnection) throws -> Data {
        var identity = connection
        identity.name = nil
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(identity)
    }

    /// Disposable artwork storage needs a stable opaque account namespace, independently of Keychain availability.
    static func artworkScope(for connection: PlaylistConnection) throws -> String {
        SHA256.hash(data: try data(for: connection)).map { String(format: "%02x", $0) }.joined()
    }

    static func scope(for connection: PlaylistConnection, key: SymmetricKey) throws -> String {
        HMAC<SHA256>.authenticationCode(for: try data(for: connection), using: key)
            .map { String(format: "%02x", $0) }.joined()
    }
}
