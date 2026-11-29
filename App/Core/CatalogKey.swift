import CryptoKit
import Foundation
import Security

/// Kept separate from connections: removing a playlist never rotates another scope's cache key.
enum CatalogKey {
    static func loadOrCreate() throws -> Data {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.erhan.harboriptv.catalog", kSecAttrAccount as String: "encryption-key.v1"]
        func read() throws -> Data? {
            var request = query
            request[kSecReturnData as String] = true
            request[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(request as CFDictionary, &result)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = result as? Data, data.count == 32 else { throw CatalogStoreError.corrupt }
            return data
        }
        if let data = try read() { return data }
        let data = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem, let saved = try read() else { throw CatalogStoreError.database }
        return saved
    }
}
