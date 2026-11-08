import Foundation
import Security

/// Where the login token is kept between launches.
protocol TokenStore {
    func load() -> String?
    func save(_ token: String)
    func delete()
}

/// The Keychain, so the token is encrypted at rest and never in UserDefaults
/// (docs/System_Architecture.md §3, local storage).
struct KeychainTokenStore: TokenStore {
    var service = "com.DER.FantasyMadness.auth"
    var account = "loginToken"

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func load() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func save(_ token: String) {
        delete()
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        // Readable only on this device, once it's been unlocked after a restart.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    func delete() {
        SecItemDelete(query as CFDictionary)
    }
}

/// For previews and tests.
final class InMemoryTokenStore: TokenStore {
    private(set) var token: String?

    init(token: String? = nil) {
        self.token = token
    }

    func load() -> String? { token }
    func save(_ token: String) { self.token = token }
    func delete() { token = nil }
}
