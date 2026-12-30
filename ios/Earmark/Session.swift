import Foundation
import Security

/// Login state. The token lives in the Keychain; the server address in UserDefaults.
@MainActor
final class Session: ObservableObject {
    static let defaultServer = "http://100.96.209.127:13378"

    @Published private(set) var user: AbsUser?
    @Published private(set) var restoring = true
    let api: API

    init() {
        let server = UserDefaults.standard.string(forKey: "earmark.server") ?? Session.defaultServer
        api = API(server: URL(string: server) ?? URL(string: Session.defaultServer)!, token: Keychain.read("earmark.token"))
    }

    var serverString: String { api.server.absoluteString }

    func restore() async {
        defer { restoring = false }
        guard api.token != nil else { return }
        do { user = try await api.me() } catch let e as APIError where e.status == 401 { signOut() } catch {
            // Offline or server down: stay signed in with what we have.
            user = AbsUser(id: "", username: UserDefaults.standard.string(forKey: "earmark.username") ?? "", token: api.token, mediaProgress: nil)
        }
    }

    func signIn(server: String, username: String, password: String) async throws {
        var s = server.trimmingCharacters(in: .whitespaces)
        if !s.contains("://") { s = "http://" + s }
        guard let url = URL(string: s) else { throw APIError(message: "That server address doesn't look right.", status: 0) }
        api.server = url
        api.token = nil
        let u = try await api.login(username: username, password: password)
        api.token = u.token
        Keychain.write("earmark.token", u.token ?? "")
        UserDefaults.standard.set(s, forKey: "earmark.server")
        UserDefaults.standard.set(u.username, forKey: "earmark.username")
        user = u
    }

    func signOut() {
        api.token = nil
        Keychain.delete("earmark.token")
        user = nil
    }
}

enum Keychain {
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "earmark", kSecAttrAccount as String: key]
    }
    static func read(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func write(_ key: String, _ value: String) {
        delete(key)
        var q = query(key)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
    static func delete(_ key: String) { SecItemDelete(query(key) as CFDictionary) }
}
