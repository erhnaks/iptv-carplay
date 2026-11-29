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

    static func scope(for connection: PlaylistConnection, key: SymmetricKey) throws -> String {
        HMAC<SHA256>.authenticationCode(for: try data(for: connection), using: key)
            .map { String(format: "%02x", $0) }.joined()
    }
}
