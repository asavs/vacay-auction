import Foundation
import Security

/// One secret in the Keychain, with a UserDefaults fallback for builds without
/// Keychain entitlements (for example `swift run` of the unsigned macOS app).
public enum Keychain {
    public static func string(service: String, account: String, fallback: UserDefaults) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data, let value = String(data: data, encoding: .utf8) {
            return value
        }
        return fallback.string(forKey: "keychainFallback." + service)
    }

    public static func set(_ value: String?, service: String, account: String, fallback: UserDefaults) {
        delete(service: service, account: account)
        guard let value, let data = value.data(using: .utf8) else {
            fallback.removeObject(forKey: "keychainFallback." + service)
            return
        }
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
        ]
        if SecItemAdd(item as CFDictionary, nil) != errSecSuccess {
            // No Keychain access here (unsigned build): keep it with the other preferences.
            fallback.set(value, forKey: "keychainFallback." + service)
        }
    }

    public static func delete(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
