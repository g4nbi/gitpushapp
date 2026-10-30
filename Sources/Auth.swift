import Foundation
import Security

// Keychain, dengan fallback ke UserDefaults (untuk IPA unsigned/sideload
// yang kadang tidak punya akses keychain).
enum SecretStore {
    private static let service = "com.gitpush.app"

    private static func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }

    static func set(_ value: String, for key: String) {
        SecItemDelete(query(key) as CFDictionary)
        var add = query(key)
        add[kSecValueData as String] = Data(value.utf8)
        let status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecSuccess {
            UserDefaults.standard.removeObject(forKey: "fallback." + key)
        } else {
            UserDefaults.standard.set(value, forKey: "fallback." + key)
        }
    }

    static func get(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
           let data = out as? Data,
           let s = String(data: data, encoding: .utf8) {
            return s
        }
        return UserDefaults.standard.string(forKey: "fallback." + key)
    }

    static func remove(_ key: String) {
        SecItemDelete(query(key) as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "fallback." + key)
    }
}

@MainActor
final class AuthStore: ObservableObject {
    @Published private(set) var token: String?
    @Published private(set) var user: GHUser?

    init() {
        token = SecretStore.get("token")
        if token != nil {
            Task { await refreshUser() }
        }
    }

    var api: GitHubAPI? {
        guard let t = token else { return nil }
        return GitHubAPI(token: t)
    }

    func signIn(token newToken: String) async throws {
        let u = try await GitHubAPI(token: newToken).currentUser()
        SecretStore.set(newToken, for: "token")
        user = u
        token = newToken
    }

    func signOut() {
        SecretStore.remove("token")
        token = nil
        user = nil
    }

    func refreshUser() async {
        guard let api = api else { return }
        do {
            user = try await api.currentUser()
        } catch let e as APIError {
            if case .http(let code, _) = e, code == 401 { signOut() }
        } catch {}
    }
}

// GitHub OAuth Device Flow: tidak butuh client secret / backend.
enum DeviceFlow {
    struct Code: Decodable {
        let deviceCode: String
        let userCode: String
        let verificationUri: String
        let expiresIn: Int
        let interval: Int
    }

    private struct Poll: Decodable {
        let accessToken: String?
        let error: String?
    }

    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }

    private static func post(_ urlString: String, _ params: [String: String]) async throws -> Data {
        guard let url = URL(string: urlString) else { throw APIError.other("Invalid URL") }
        var comps = URLComponents()
        comps.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = (comps.percentEncodedQuery ?? "").data(using: .utf8)
        let (data, _) = try await URLSession.shared.data(for: req)
        return data
    }

    private static func errorText(_ data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let d = obj["error_description"] as? String { return d }
            if let e = obj["error"] as? String { return e }
            if let m = obj["message"] as? String { return m }
        }
        return "Login failed"
    }

    static func start(clientID: String) async throws -> Code {
        let data = try await post("https://github.com/login/device/code", [
            "client_id": clientID,
            "scope": Config.scopes
        ])
        if let code = try? decoder().decode(Code.self, from: data) { return code }
        throw APIError.other(errorText(data))
    }

    static func waitForToken(clientID: String, code: Code) async throws -> String {
        var interval = max(code.interval, 5)
        let deadline = Date().addingTimeInterval(TimeInterval(code.expiresIn))
        while Date() < deadline {
            try await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)
            try Task.checkCancellation()
            let data = try await post("https://github.com/login/oauth/access_token", [
                "client_id": clientID,
                "device_code": code.deviceCode,
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code"
            ])
            guard let poll = try? decoder().decode(Poll.self, from: data) else {
                throw APIError.other(errorText(data))
            }
            if let token = poll.accessToken { return token }
            switch poll.error ?? "" {
            case "authorization_pending": continue
            case "slow_down": interval += 5
            case "expired_token": throw APIError.other("Code expired. Try again.")
            case "access_denied": throw APIError.other("Access denied.")
            default: throw APIError.other(errorText(data))
            }
        }
        throw APIError.other("Code expired. Try again.")
    }
}
