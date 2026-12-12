import Foundation

public struct APIError: LocalizedError, Sendable {
    public var status: Int
    public var message: String
    public var errorDescription: String? { message }
}

/// Talks to the same Cloudflare Worker as www.milesgrant.golf. The website signs in with a cookie
/// (`mgg_s`); the apps send the same session token as `Authorization: Bearer`.
public final class APIClient: Sendable {
    public static let production = URL(string: "https://www.milesgrant.golf")!

    public let baseURL: URL
    public let tokens: TokenStore
    let session: URLSession

    public init(baseURL: URL = APIClient.production, tokens: TokenStore = TokenStore(), session: URLSession = .shared) {
        self.baseURL = baseURL
        self.tokens = tokens
        self.session = session
    }

    public var isSignedIn: Bool { tokens.read() != nil }

    // MARK: Sign-in

    /// Web page to open in ASWebAuthenticationSession. `native=1` makes the Worker finish by redirecting to
    /// `milesgrant://auth?token=…` instead of setting a cookie.
    public func signInURL(provider: String) -> URL {
        var c = URLComponents(url: baseURL.appending(path: "/api/auth/\(provider)"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "native", value: "1")]
        return c.url!
    }

    public static let callbackScheme = "milesgrant"

    /// Pulls the session token out of the `milesgrant://auth?token=…` callback and stores it.
    @discardableResult
    public func completeSignIn(callback: URL) -> Bool {
        guard let token = URLComponents(url: callback, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "token" })?.value, !token.isEmpty else { return false }
        tokens.save(token)
        return true
    }

    public func signOut() async {
        _ = try? await send("/api/auth/signout", method: "POST") as [String: Bool]
        tokens.clear()
    }

    /// Permanently deletes the signed-in account on the server (App Review 5.1.1(v)), then forgets the token.
    public func deleteAccount() async throws {
        _ = try await send("/api/me", method: "DELETE") as DeleteResponse
        tokens.clear()
    }

    struct DeleteResponse: Decodable { let ok: Bool }

    // MARK: Endpoints (see worker/index.js)

    public func me() async throws -> User? { try await send("/api/me", as: MeResponse.self).user }

    public func createRound(tee: TeeKind, type: RoundType) async throws -> CreateRoundResponse {
        try await send("/api/rounds", method: "POST", body: ["teeSelection": tee.databaseValue, "roundType": type.rawValue])
    }

    public func saveScore(roundPlayerId: String, hole: Int, strokes: Int) async throws -> Score {
        struct Body: Encodable { let roundPlayerId: String; let holeNumber: Int; let strokes: Int }
        return try await send("/api/scores", method: "PUT", body: Body(roundPlayerId: roundPlayerId, holeNumber: hole, strokes: strokes))
    }

    public func finalizeRound(id: String, type: RoundType?) async throws {
        let _: [String: Bool] = try await send("/api/rounds/\(id)/finalize", method: "POST", body: ["roundType": type?.rawValue])
    }

    public func roundHistory() async throws -> [Round] { try await send("/api/rounds/history") }
    public func leaderboard() async throws -> Leaderboard { try await send("/api/leaderboard") }
    public func pins() async throws -> [Pin] { try await send("/api/pins", as: PinsResponse.self).pins }
    public func lightning() async throws -> LightningResponse { try await send("/api/lightning") }

    /// Lightning alerts by push. Works signed in or not; when signed in the Bearer token links the device
    /// to the account (re-register after signing in or out to update that).
    public func registerPush(token: String, environment: PushEnvironment = .current, alertsEnabled: Bool = true) async throws {
        struct Body: Encodable { let token: String; let env: String; let platform: String; let alertsEnabled: Bool }
        let _: [String: Bool] = try await send("/api/push/register", method: "POST",
                                               body: Body(token: token, env: environment.rawValue, platform: "ios", alertsEnabled: alertsEnabled))
    }

    /// "Contact the creator": the server stores the message and forwards it; no address is in the app.
    public func contact(message: String, replyTo: String?) async throws {
        struct Body: Encodable { let message: String; let replyTo: String? }
        let r = replyTo?.isEmpty == false ? replyTo : nil
        let _: [String: Bool] = try await send("/api/contact", method: "POST", body: Body(message: message, replyTo: r))
    }

    public func unregisterPush(token: String) async throws {
        let _: [String: Bool] = try await send("/api/push/register", method: "DELETE", body: ["token": token])
    }

    /// Admins only: set today's pin for a hole from where they stand.
    public func setPin(hole: Int, at spot: Coordinate, accuracyMeters: Double?) async throws -> [Pin] {
        struct Body: Encodable { let lat: Double; let lng: Double; let accuracy_m: Double?; let set_at: String }
        let body = Body(lat: spot.lat, lng: spot.lng, accuracy_m: accuracyMeters, set_at: ISO8601DateFormatter().string(from: .now))
        return try await send("/api/pins/\(hole)", method: "PUT", body: body, as: PinsResponse.self).pins
    }

    /// Whether the signed-in golfer is an admin (the Worker's admin page answers only for admins).
    /// The admin list itself lives only on the server.
    public func isAdmin() async -> Bool {
        struct Anything: Decodable { init(from decoder: Decoder) throws {} }
        guard isSignedIn else { return false }
        return (try? await send("/api/admin/users", as: Anything.self)) != nil
    }

    // MARK: Plumbing

    struct Empty: Encodable {}

    func send<T: Decodable>(_ path: String, method: String = "GET", as: T.Type = T.self) async throws -> T {
        try await send(path, method: method, body: nil as Empty?, as: T.self)
    }

    func send<T: Decodable, B: Encodable>(_ path: String, method: String = "GET", body: B?, as: T.Type = T.self) async throws -> T {
        // appending(path:) would escape a "?", so a query string is added separately.
        let parts = path.split(separator: "?", maxSplits: 1).map(String.init)
        var url = baseURL.appending(path: parts[0])
        if parts.count == 2, var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            c.percentEncodedQuery = parts[1]
            url = c.url ?? url
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "accept")
        if let token = tokens.read() { req.setValue("Bearer \(token)", forHTTPHeaderField: "authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = try JSONEncoder().encode(body)
        }
        let (data, res) = try await session.data(for: req)
        let status = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let msg = (try? JSONDecoder().decode(APIErrorBody.self, from: data))?.error ?? "Request failed (\(status))"
            if status == 401 { tokens.clear() }
            throw APIError(status: status, message: msg)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
