import Foundation
import Security

/// Copies of the accounts' logins in the phone's Keychain. They stay there when the app is removed.
public enum PingoVault {
    private static let service = "app.pingogram.sessions"

    private static func query(_ user: Int64?) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: self.service]
        if let user {
            query[kSecAttrAccount as String] = String(user)
        }
        return query
    }

    public static func all() -> [PingoSession] {
        var query = self.query(nil)
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let items = found as? [[String: Any]] else {
            return []
        }
        return items.compactMap { ($0[kSecValueData as String] as? Data).flatMap { try? JSONDecoder().decode(PingoSession.self, from: $0) } }
            .filter { $0.isWhole }.sorted { $0.user < $1.user }
    }

    /// False when the Keychain refuses, as it can with some ways of signing the app.
    @discardableResult
    public static func save(_ session: PingoSession) -> Bool {
        guard session.isWhole, let data = try? JSONEncoder().encode(session) else {
            return false
        }
        // Never leaves this phone, not even in its backups.
        let value: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(self.query(session.user) as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            return SecItemAdd(self.query(session.user).merging(value) { $1 } as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    public static func remove(_ user: Int64) {
        SecItemDelete(self.query(user) as CFDictionary)
    }

    public static func removeAll() {
        SecItemDelete(self.query(nil) as CFDictionary)
    }
}
