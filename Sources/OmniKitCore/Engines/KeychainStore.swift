import Foundation
import Security

/// Lightweight zero-dependency macOS Keychain wrapper for storing user-provided API keys securely.
public enum OmniKeychainStore {
    public static let defaultService = "com.omnikit.app.secrets"
    private static let lock = NSRecursiveLock()
    private static var ephemeralCache: [String: String] = [:]

    private static var shouldUseEphemeralOnly: Bool {
        if NSClassFromString("XCTestCase") != nil {
            return true
        }
        let procName = ProcessInfo.processInfo.processName.lowercased()
        if procName.contains("xctest") || procName.contains("swiftpm-testing-helper") {
            return true
        }
        let env = ProcessInfo.processInfo.environment
        if env["XCTestConfigurationFilePath"] != nil || env["OMNIKIT_EPHEMERAL_KEYCHAIN"] == "1" {
            return true
        }
        let args = ProcessInfo.processInfo.arguments
        return args.contains("--smoke-test") || args.contains("--render-previews")
    }

    @discardableResult
    public static func save(secret: String, forAccount account: String, service: String = defaultService) -> Bool {
        let cacheKey = "\(service)::\(account)"
        lock.lock()
        defer { lock.unlock() }

        if shouldUseEphemeralOnly {
            if secret.isEmpty {
                ephemeralCache.removeValue(forKey: cacheKey)
            } else {
                ephemeralCache[cacheKey] = secret
            }
            return true
        }

        if secret.isEmpty {
            delete(forAccount: account, service: service)
            return true
        }

        guard let data = secret.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let lookupStatus = SecItemCopyMatching(query as CFDictionary, nil)
        var writeStatus: OSStatus
        if lookupStatus == errSecSuccess {
            writeStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        } else {
            var addItem = query
            addItem[kSecValueData as String] = data
            addItem[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            writeStatus = SecItemAdd(addItem as CFDictionary, nil)
            if writeStatus == errSecDuplicateItem {
                writeStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            }
        }
        return writeStatus == errSecSuccess
    }

    public static func load(forAccount account: String, service: String = defaultService) -> String? {
        let cacheKey = "\(service)::\(account)"
        lock.lock()
        defer { lock.unlock() }

        if shouldUseEphemeralOnly {
            return ephemeralCache[cacheKey]
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess,
           let data = result as? Data,
           let decoded = String(data: data, encoding: .utf8) {
            return decoded
        }
        return nil
    }

    public static func delete(forAccount account: String, service: String = defaultService) {
        let cacheKey = "\(service)::\(account)"
        lock.lock()
        defer { lock.unlock() }

        if shouldUseEphemeralOnly {
            ephemeralCache.removeValue(forKey: cacheKey)
            return
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
