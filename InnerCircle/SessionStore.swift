import Foundation
import Security

enum SessionStore {
    private static func query(_ server: Server) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "store.v4rs.innercircle.session",
         kSecAttrAccount as String: server.url.absoluteString]
    }

    static func clear(_ server: Server) {
        SecItemDelete(query(server) as CFDictionary)
    }

    static func save(_ data: Data, for server: Server, lockedAccess: Bool = false) throws {
        var item = query(server)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = lockedAccess ? kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly : kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        clear(server)
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw Feedback.storage }
    }

    static func load(_ server: Server) -> String? {
        var item = query(server)
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        guard let token = try? Server.token(data) else {
            clear(server)
            return nil
        }
        return token
    }
}
