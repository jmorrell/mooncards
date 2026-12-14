import Foundation
import Security

enum APIError: LocalizedError {
    case invalidURL, invalidResponse, unauthorized, offline, credential
    case server(Int, String)
    case transport(URLError)

    var errorDescription: String? {
        switch self {
        case .invalidURL: "Enter an HTTPS server URL, or a local development URL."
        case .invalidResponse: "The server sent an unexpected response. Check the server URL."
        case .unauthorized: "Your session expired. Sign in to sync your changes."
        case .offline: "You’re offline. Reconnect to use this feature."
        case .credential: "Couldn’t save your API key in Keychain. Please try again."
        case .server(_, let message): message
        case .transport(let error): error.localizedDescription
        }
    }
}

struct APIClient {
    static let defaultURL = URL(string: "https://mooncards.jeremymorrell.workers.dev")!
    static let sharedSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = HTTPCookieStorage.shared
        configuration.httpShouldSetCookies = true
        configuration.httpCookieAcceptPolicy = .always
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration)
    }()

    let baseURL: URL
    let bearer: String?
    let session: URLSession

    init(baseURL: URL = defaultURL, bearer: String? = nil, session: URLSession = sharedSession) {
        self.baseURL = baseURL
        self.bearer = bearer
        self.session = session
    }

    static func validatedURL(_ text: String) throws -> URL {
        guard let cleaned = MoonCore.validateServerURL(text), let url = URL(string: cleaned) else {
            throw APIError.invalidURL
        }
        return url
    }

    var mcpURL: String { baseURL.appending(path: "mcp").absoluteString }

    func mcpConfig(token: String = "YOUR_API_KEY_HERE") -> String {
        MoonCore.buildMcpConfig(baseURL: baseURL.absoluteString, token: token)
    }

    func clearCookie() {
        let storage = session.configuration.httpCookieStorage
        for cookie in storage?.cookies(for: baseURL.appending(path: "api")) ?? []
            where cookie.name == "mooncards_session" {
            storage?.deleteCookie(cookie)
        }
    }

    private struct Failure: Decodable { let error: String }
    private struct Profile: Decodable { let user: UserProfile }
    private struct OK: Decodable { let ok: Bool }
    private struct Keys: Decodable { let keys: [ApiKeyInfo] }

    private func request<Response: Decodable>(
        _ path: String, method: String = "GET", data body: Data? = nil
    ) async throws -> Response {
        var request = URLRequest(url: baseURL.appending(path: "api").appending(path: path))
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if path == "chat" { request.timeoutInterval = 120 }
        if let bearer, !bearer.isEmpty {
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
            request.httpShouldHandleCookies = false
        }
        let result: (Data, URLResponse)
        do { result = try await session.data(for: request) }
        catch let error as URLError { throw APIError.transport(error) }
        let (data, response) = result
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 && path != "auth/login" { throw APIError.unauthorized }
            let fallback = path == "chat" && http.statusCode == 404
                ? "This server doesn’t offer card chat yet."
                : HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            let failure = try? Wire.decoder.decode(Failure.self, from: data)
            throw APIError.server(http.statusCode, failure?.error ?? fallback)
        }
        do { return try Wire.decoder.decode(Response.self, from: data) }
        catch { throw APIError.invalidResponse }
    }

    func status() async throws -> AuthStatus { try await request("auth/status") }

    func authenticate(username: String, password: String, setup: Bool) async throws -> UserProfile {
        let body = try Wire.encoder.encode(["username": username.trimmed, "password": password])
        let response: Profile = try await request(setup ? "auth/setup" : "auth/login", method: "POST", data: body)
        return response.user
    }

    func logout() async throws {
        let _: OK = try await request("auth/logout", method: "POST")
    }

    func updateStyle(_ style: CardStyle) async throws -> UserProfile {
        let body = try Wire.encoder.encode(["card_style": style.rawValue])
        let response: Profile = try await request("profile", method: "PATCH", data: body)
        return response.user
    }

    func sync(_ batch: SyncRequest) async throws -> SyncResponse {
        try await request("sync", method: "POST", data: Wire.encoder.encode(batch))
    }

    func seedStarterDeck() async throws -> StarterResult { try await request("starter-deck", method: "POST") }

    func listKeys() async throws -> [ApiKeyInfo] {
        let response: Keys = try await request("keys")
        return response.keys
    }

    func mintKey(name: String) async throws -> MintedKey {
        try await request("keys", method: "POST", data: Wire.encoder.encode(["name": name]))
    }

    func revokeKey(id: Int) async throws {
        let _: OK = try await request("keys/\(id)", method: "DELETE")
    }

    func chat(_ body: ChatRequest) async throws -> ChatResponse {
        try await request("chat", method: "POST", data: Wire.encoder.encode(body))
    }
}

/// Only the optional sign-in credential goes into Keychain. Minted secrets never enter the cache.
enum SignInKey {
    private static func query(_ server: URL) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.jmorrell.mooncards.signin",
         kSecAttrAccount as String: server.absoluteString]
    }

    static func load(_ server: URL) -> String? {
        var request = query(server)
        request[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &value) == errSecSuccess,
              let bytes = value as? Data else { return nil }
        return String(data: bytes, encoding: .utf8)
    }

    static func store(_ key: String?, for server: URL) throws {
        var request = query(server)
        let deleted = SecItemDelete(request as CFDictionary)
        guard deleted == errSecSuccess || deleted == errSecItemNotFound else { throw APIError.credential }
        guard let key else { return }
        request[kSecValueData as String] = Data(key.utf8)
        request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(request as CFDictionary, nil) == errSecSuccess else { throw APIError.credential }
    }
}
