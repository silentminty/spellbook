import Foundation
import Security

/// Stored credentials. The API key only ever lives in the Keychain.
/// Keychain items outlive an uninstall, so a reinstall signs straight back in.
nonisolated struct StoredSession: Codable, Sendable, Equatable {
    var serverURL: URL
    var apiKey: String
}

nonisolated enum Keychain {
    private static let service = "app.immich-native.session"
    /// The signed-in session (server URL + API key).
    private static let account = "default"
    /// The last server URL, kept after sign-out to prefill Connect.
    private static let lastServerAccount = "lastServer"

    static func save(_ session: StoredSession) throws {
        try write(JSONEncoder().encode(session), account: account)
        // Connect keeps offering the real server after a look at the sample photos.
        guard session.serverURL != SampleLibrary.server else { return }
        try? write(Data(session.serverURL.absoluteString.utf8), account: lastServerAccount)
    }

    static func load() -> StoredSession? {
        read(account: account).flatMap { try? JSONDecoder().decode(StoredSession.self, from: $0) }
    }

    /// Removes the session (API key). The last server URL stays for Connect.
    static func clear() { delete(account: account) }

    static func lastServer() -> String? {
        read(account: lastServerAccount).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func write(_ data: Data, account: String) throws {
        delete(account: account)
        var add = query(account)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    private static func read(account: String) -> Data? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    private static func delete(account: String) { SecItemDelete(query(account) as CFDictionary) }
}
