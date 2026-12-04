import Foundation
import Security

public enum KeychainHelper {
    private static let service = "dev.lamma.prompt-beautifier"
    private static let veniceAPIKeyAccount = "venice-api-key"

    public static func saveVeniceAPIKey(_ apiKey: String) throws {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteVeniceAPIKey()
            return
        }
        let data = Data(trimmed.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: veniceAPIKeyAccount
        ]
        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    public static func loadVeniceAPIKey() -> String? {
        if let appKey = readKeychainItem(service: service, account: veniceAPIKeyAccount), !appKey.isEmpty {
            return appKey
        }
        // Auto-discover existing macOS Keychain entry (`svce = "venice-api-key"`)
        if let sharedKey = readKeychainItem(service: "venice-api-key", account: nil), !sharedKey.isEmpty {
            return sharedKey
        }
        // Optional environment variable fallback
        if let envKey = ProcessInfo.processInfo.environment["VENICE_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envKey.isEmpty {
            return envKey
        }
        return nil
    }

    private static func readKeychainItem(service: String, account: String?) -> String? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        if let account {
            query[kSecAttrAccount as String] = account
        }
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func deleteVeniceAPIKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: veniceAPIKeyAccount
        ]
        SecItemDelete(query as CFDictionary)
    }

    public static func hasVeniceAPIKey() -> Bool {
        guard let key = loadVeniceAPIKey() else { return false }
        return !key.isEmpty
    }
}
