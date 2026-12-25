import Foundation
import Security

/// Where lookup credentials live — behind a protocol so no test ever
/// touches the login keychain (the test host would prompt, and pollute).
protocol CredentialStore: AnyObject {
    func password(service: String, account: String) -> String?
    func set(_ password: String, service: String, account: String)
    func delete(service: String, account: String)
    /// Forget any cached answer for this credential, so the next read asks
    /// the backing store again — the settings pane's Check button, after
    /// the operator fixed things outside the app. A requirement (with the
    /// no-op default below) so it dispatches through the existential.
    func invalidate(service: String, account: String)
}

extension CredentialStore {
    /// A plain store has no cache to forget.
    func invalidate(service: String, account: String) {}
}

/// The real store: one generic-password item per lookup service in the
/// login keychain, reached through `CachingCredentialStore.shared`.
///
/// Each item carries the list of apps allowed to read it, and *Always Allow*
/// adds one. A deleted and re-created item starts that list again with only
/// the app that wrote it, so a password is changed in place wherever the
/// keychain lets it be: this store must never cost another copy of the app
/// its permission (operator report, 2026-12-25).
final class KeychainStore: CredentialStore {
    /// The three calls that change the keychain, so a test can stand in for
    /// them and never reach the real one.
    struct Writes {
        var update: (CFDictionary, CFDictionary) -> OSStatus = SecItemUpdate
        var add: (CFDictionary) -> OSStatus = { SecItemAdd($0, nil) }
        var delete: (CFDictionary) -> OSStatus = SecItemDelete
    }

    private let writes: Writes

    init(writes: Writes = Writes()) {
        self.writes = writes
    }

    func password(service: String, account: String) -> String? {
        var query = base(service: service, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    func set(_ password: String, service: String, account: String) {
        let item = base(service: service, account: account)
        let value: [String: Any] = [kSecValueData as String: Data(password.utf8)]
        let status = writes.update(item as CFDictionary, value as CFDictionary)
        if status == errSecSuccess { return }
        // An item this copy may not change is replaced: the operator typed a
        // new password, and it has to be saved.
        if status != errSecItemNotFound { delete(service: service, account: account) }
        _ = writes.add(item.merging(value) { $1 } as CFDictionary)
    }

    func delete(service: String, account: String) {
        _ = writes.delete(base(service: service, account: account) as CFDictionary)
    }

    private func base(service: String, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

/// Test double — what the client tests inject.
final class InMemoryCredentialStore: CredentialStore {
    private var values: [String: String] = [:]
    func password(service: String, account: String) -> String? {
        values["\(service)|\(account)"]
    }
    func set(_ password: String, service: String, account: String) {
        values["\(service)|\(account)"] = password
    }
    func delete(service: String, account: String) {
        values.removeValue(forKey: "\(service)|\(account)")
    }
}
