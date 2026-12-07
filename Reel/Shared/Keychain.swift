import Foundation
import Security

/// Minimal Keychain wrapper for the server password and access tokens.
enum Keychain {
    private static let service = "com.bjartur.reel"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status != errSecSuccess && status != errSecItemNotFound { logFailure("Reading \(account) from the Keychain", KeychainError(status: status)) }
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String?, for account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(add as CFDictionary, nil)
        if status != errSecSuccess { logFailure("Saving \(account) in the Keychain", KeychainError(status: status)) }
    }
}

/// A Keychain call that didn't work, with the system's reason.
struct KeychainError: Error, CustomStringConvertible {
    let status: OSStatus
    var description: String {
        "\(status) \((SecCopyErrorMessageString(status, nil) as String?) ?? "")"
    }
}

enum DeviceIdentity {
    /// Stable per-install identifier Jellyfin uses to tell devices apart.
    static var id: String {
        if let existing = UserDefaults.standard.string(forKey: "reel.deviceId") { return existing }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: "reel.deviceId")
        return new
    }
}
