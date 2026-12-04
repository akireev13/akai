import Foundation
import Security

enum Keychain {
    static let service = "dev.kireyeu.akai"

    static func data(for account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }

    @discardableResult
    static func set(_ data: Data?, for account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        guard let data else { return true }
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }
}

enum CredentialStore {
    private static let account = "credentials"

    static func load() -> HubCredentials? {
        guard let data = Keychain.data(for: account) else { return nil }
        return try? JSONDecoder().decode(HubCredentials.self, from: data)
    }

    static func save(_ credentials: HubCredentials?) {
        Keychain.set(credentials.flatMap { try? JSONEncoder().encode($0) }, for: account)
    }
}
