import Foundation
import CryptoKit
import Security

struct SavedLogin: Equatable, Sendable {
    var address: String
    var https: Bool
    var username: String
}

/// Passwords live in the device-only Keychain; router details stay in UserDefaults.
enum CredentialStore {
    private static let service = "woydo.router.password"
    // Never read this namespace: its entries may require biometric authentication.
    private static let oldBiometricService = "woydo.router.biometric"
    private static let oldLegacyService = "woydo.router"
    private static let oldLegacyAccount = "router"

    private enum Key {
        static let address = "login.address"
        static let https = "login.https"
        static let username = "login.username"
    }

    @discardableResult
    static func saveLogin(_ login: SavedLogin, password: String) -> Bool {
        let account = credentialAccount(for: login)
        var item = query(service: service, account: account)
        item[kSecValueData as String] = Data(password.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let update = [kSecValueData as String: Data(password.utf8)]
        let status = SecItemUpdate(query(service: service, account: account) as CFDictionary, update as CFDictionary)
        let saved = status == errSecSuccess || (status == errSecItemNotFound && SecItemAdd(item as CFDictionary, nil) == errSecSuccess)
        guard saved else { return false }

        let defaults = UserDefaults.standard
        defaults.set(login.address, forKey: Key.address)
        defaults.set(login.https, forKey: Key.https)
        defaults.set(login.username, forKey: Key.username)
        return true
    }

    static func savedLogin() -> SavedLogin? {
        let defaults = UserDefaults.standard
        guard let address = defaults.string(forKey: Key.address), !address.isEmpty else { return nil }
        return SavedLogin(
            address: address,
            https: defaults.object(forKey: Key.https) as? Bool ?? true,
            username: defaults.string(forKey: Key.username) ?? "root"
        )
    }

    static func password(for login: SavedLogin) throws -> String? {
        var item = query(service: service, account: credentialAccount(for: login))
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let password = String(data: data, encoding: .utf8) else {
            throw CredentialError.keychainReadFailed(status)
        }
        return password
    }

    static func pinnedCertificate(for router: String) -> String? {
        UserDefaults.standard.string(forKey: "tls.pin.\(router.lowercased())")
    }

    static func pinCertificate(_ fingerprint: String, for router: String) {
        UserDefaults.standard.set(fingerprint, forKey: "tls.pin.\(router.lowercased())")
    }

    static func removePinnedCertificate(for router: String) {
        UserDefaults.standard.removeObject(forKey: "tls.pin.\(router.lowercased())")
    }

    static func deletePassword() -> Bool {
        // Delete legacy records without querying or reading their protected values.
        let currentDeleted = delete(query(service: service))
        let biometricDeleted = delete(query(service: oldBiometricService))
        let legacyDeleted = delete(query(service: oldLegacyService, account: oldLegacyAccount))
        return currentDeleted && biometricDeleted && legacyDeleted
    }

    static func deletePassword(for login: SavedLogin) -> Bool {
        delete(query(service: service, account: credentialAccount(for: login)))
    }

    private static func query(service: String, account: String? = nil) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        if let account { query[kSecAttrAccount as String] = account }
        return query
    }

    private static func delete(_ query: [String: Any]) -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    static func credentialAccount(for login: SavedLogin) -> String {
        let identity = "\(login.https ? "https" : "http")\n\(login.address)\n\(login.username)"
        let digest = SHA256.hash(data: Data(identity.utf8))
        return "router.\(digest.map { String(format: "%02x", $0) }.joined())"
    }
}

enum CredentialError: Error {
    case keychainReadFailed(OSStatus)
}
