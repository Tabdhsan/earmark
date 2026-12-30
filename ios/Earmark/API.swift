import Foundation

struct APIError: LocalizedError {
    let message: String
    let status: Int
    var errorDescription: String? { message }
}

/// Talks straight to the Audiobookshelf server (no proxy needed in a native app).
@MainActor
final class API {
    var server: URL
    var token: String?

    private var base: String {
        var s = server.absoluteString
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    init(server: URL, token: String?) {
        self.server = server
        self.token = token
    }

    private func request<T: Decodable>(_ path: String, method: String = "GET", body: Encodable? = nil) async throws -> T {
        guard let url = URL(string: base + "/" + path) else { throw APIError(message: "Bad server address.", status: 0) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body { req.httpBody = try JSONEncoder().encode(AnyEncodable(body)) }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw APIError(message: "Session expired. Please sign in again.", status: 401) }
        guard (200..<300).contains(status) else {
            throw APIError(message: String(data: data, encoding: .utf8).flatMap { $0.isEmpty ? nil : $0 } ?? "Request failed (\(status))", status: status)
        }
        if T.self == Empty.self { return Empty() as! T }
        return try JSONDecoder().decode(T.self, from: data)
    }

    struct Empty: Decodable {}
    private struct LoginBody: Encodable { let username: String; let password: String }
    private struct LoginResponse: Decodable { let user: AbsUser }
    private struct LibrariesResponse: Decodable { let libraries: [AbsLibrary] }
    private struct ItemsResponse: Decodable { let results: [AbsLibraryItem] }
    private struct ProgressBody: Encodable { let currentTime: Double; let duration: Double; let progress: Double; let isFinished: Bool }

    func login(username: String, password: String) async throws -> AbsUser {
        let r: LoginResponse = try await request("login", method: "POST", body: LoginBody(username: username, password: password))
        guard r.user.token != nil else { throw APIError(message: "Login worked but no token came back.", status: 500) }
        return r.user
    }

    func me() async throws -> AbsUser { try await request("api/me") }

    func libraries() async throws -> [AbsLibrary] {
        let r: LibrariesResponse = try await request("api/libraries")
        return r.libraries
    }

    func items(library: String) async throws -> [AbsLibraryItem] {
        let r: ItemsResponse = try await request("api/libraries/\(library)/items?limit=0")
        return r.results.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func item(_ id: String) async throws -> AbsLibraryItem { try await request("api/items/\(id)") }

    func progress(_ id: String) async -> AbsMediaProgress? { try? await request("api/me/progress/\(id)") }

    func saveProgress(_ id: String, current: Double, duration: Double, finished: Bool = false) async {
        let p = duration > 0 ? current / duration : 0
        let _: Empty? = try? await request("api/me/progress/\(id)", method: "PATCH",
                                           body: ProgressBody(currentTime: current, duration: duration, progress: p, isFinished: finished))
    }

    func coverURL(_ id: String) -> URL? { tokenized("api/items/\(id)/cover") }
    func streamURL(item: String, ino: String) -> URL? { tokenized("api/items/\(item)/file/\(ino)") }

    private func tokenized(_ path: String) -> URL? {
        var c = URLComponents(string: base + "/" + path)
        if let token { c?.queryItems = [URLQueryItem(name: "token", value: token)] }
        return c?.url
    }
}

private struct AnyEncodable: Encodable {
    let value: Encodable
    init(_ v: Encodable) { value = v }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}
