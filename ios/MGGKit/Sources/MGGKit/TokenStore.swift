import Foundation
import Security

/// Keeps the Worker session token in the Keychain (shared by the iPhone and Watch apps through an
/// access group once signing is set up; works per-app until then).
public struct TokenStore: Sendable {
    let service: String
    let account = "mgg_s"
    let accessGroup: String?

    /// `service` is only changed by tests, so they never read or clear the apps' real token.
    public init(accessGroup: String? = nil, service: String = "golf.milesgrant.session") {
        self.accessGroup = accessGroup
        self.service = service
    }

    private func query() -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
        return q
    }

    public func read() -> String? {
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func save(_ token: String) {
        SecItemDelete(query() as CFDictionary)
        var q = query()
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }

    public func clear() { SecItemDelete(query() as CFDictionary) }
}
