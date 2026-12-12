import Testing
import Foundation
@testable import MGGKit

/// Answers APIClient requests in tests without touching the network. One handler at a time, so the
/// suite that uses it runs serialized.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    struct Seen: Sendable { var method: String; var path: String; var query: String?; var headers: [String: String]; var body: Data? }
    nonisolated(unsafe) static var reply: (status: Int, body: String) = (200, "{}")
    nonisolated(unsafe) static var seen: [Seen] = []
    static let lock = NSLock()

    static func reset(status: Int, body: String) {
        lock.lock(); defer { lock.unlock() }
        reply = (status, body); seen = []
    }
    static var last: Seen? { lock.lock(); defer { lock.unlock() }; return seen.last }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var data = Data(); var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let n = stream.read(&buf, maxLength: buf.count); if n <= 0 { break }; data.append(buf, count: n) }
            body = data
        }
        let url = request.url!
        Self.lock.lock()
        Self.seen.append(Seen(method: request.httpMethod ?? "GET", path: url.path, query: url.query,
                              headers: Dictionary((request.allHTTPHeaderFields ?? [:]).map { ($0.key.lowercased(), $0.value) },
                                                 uniquingKeysWith: { a, _ in a }), body: body))
        let (status, text) = Self.reply
        Self.lock.unlock()
        let res = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["content-type": "application/json"])!
        client?.urlProtocol(self, didReceive: res, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite(.serialized) struct APIClientTests {
    /// A client whose token lives under a test-only Keychain service (empty), talking to the stub.
    func client() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return APIClient(baseURL: URL(string: "https://example.test")!,
                         tokens: TokenStore(service: "golf.milesgrant.tests.\(UUID().uuidString)"),
                         session: URLSession(configuration: config))
    }

    func json(_ data: Data?) -> [String: Any] {
        (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
    }

    @Test func leaderboardDecodesAndSendsNoTokenWhenSignedOut() async throws {
        StubProtocol.reset(status: 200, body: """
        {"eighteen":[{"user_id":"u1","full_name":"Pat","rounds_played":3,"total_strokes":210,"avg_score":70.0}],"nine":[]}
        """)
        let board = try await client().leaderboard()
        #expect(board.eighteen.first?.full_name == "Pat")
        #expect(board.eighteen.first?.id == "u1")
        #expect(board.nine.isEmpty)
        let req = try #require(StubProtocol.last)
        #expect(req.method == "GET")
        #expect(req.path == "/api/leaderboard")
        #expect(req.headers["authorization"] == nil)
        #expect(req.headers["accept"] == "application/json")
    }

    @Test func createRoundSendsTeeLabelAndType() async throws {
        StubProtocol.reset(status: 200, body: """
        {"round":{"id":"r1","status":"open","round_type":"all18"},
         "roundPlayer":{"id":"rp1","round_id":"r1","user_id":"u1","tee_selection":"White"}}
        """)
        let made = try await client().createRound(tee: .mens, type: .all18)
        #expect(made.round.id == "r1")
        #expect(made.roundPlayer.tee_selection == "White")
        let req = try #require(StubProtocol.last)
        #expect(req.method == "POST")
        #expect(req.path == "/api/rounds")
        #expect(req.headers["content-type"] == "application/json")
        let body = json(req.body)
        #expect(body["teeSelection"] as? String == "White")
        #expect(body["roundType"] as? String == "all18")
    }

    @Test func saveScoreUsesWorkerFieldNames() async throws {
        StubProtocol.reset(status: 200, body: #"{"id":"s1","round_player_id":"rp1","hole_number":7,"strokes":4}"#)
        let score = try await client().saveScore(roundPlayerId: "rp1", hole: 7, strokes: 4)
        #expect(score.hole_number == 7 && score.strokes == 4)
        let req = try #require(StubProtocol.last)
        #expect(req.method == "PUT")
        #expect(req.path == "/api/scores")
        let body = json(req.body)
        #expect(body["roundPlayerId"] as? String == "rp1")
        #expect(body["holeNumber"] as? Int == 7)
        #expect(body["strokes"] as? Int == 4)
    }

    @Test func pinsUnwrapAndLightningToleratesMissingFields() async throws {
        StubProtocol.reset(status: 200, body: #"{"pins":[{"hole":3,"lat":27.2,"lng":-80.2,"set_at":"2026-12-01T12:00:00Z"}]}"#)
        let pins = try await client().pins()
        #expect(pins.count == 1)
        #expect(pins[0].coordinate == Coordinate(lat: 27.2, lng: -80.2))
        #expect(pins[0].accuracy_m == nil)

        StubProtocol.reset(status: 200, body: #"{"ok":false,"error":"feed down"}"#)
        let l = try await client().lightning()
        #expect(!l.ok && l.strikes == nil && l.error == "feed down")
    }

    @Test func serverErrorMessageIsPassedThrough() async throws {
        StubProtocol.reset(status: 403, body: #"{"error":"Admins only"}"#)
        do {
            _ = try await client().setPin(hole: 5, at: Coordinate(lat: 27, lng: -80), accuracyMeters: 4)
            Issue.record("expected an error")
        } catch let e as APIError {
            #expect(e.status == 403)
            #expect(e.localizedDescription == "Admins only")
        }
        let req = try #require(StubProtocol.last)
        #expect(req.method == "PUT")
        #expect(req.path == "/api/pins/5")
        let body = json(req.body)
        #expect(body["accuracy_m"] as? Double == 4)
        #expect((body["set_at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) } != nil)
    }

    @Test func errorWithoutJSONBodyGetsPlainMessage() async throws {
        StubProtocol.reset(status: 502, body: "<html>Bad gateway</html>")
        do {
            _ = try await client().roundHistory()
            Issue.record("expected an error")
        } catch let e as APIError {
            #expect(e.status == 502)
            #expect(e.message == "Request failed (502)")
        }
    }

    @Test func finalizeSendsNullTypeWhenUnknown() async throws {
        StubProtocol.reset(status: 200, body: #"{"ok":true}"#)
        try await client().finalizeRound(id: "r9", type: nil)
        let req = try #require(StubProtocol.last)
        #expect(req.method == "POST")
        #expect(req.path == "/api/rounds/r9/finalize")
        // Encoded dictionary with a nil value: the key is present as null (the Worker treats it as "keep").
        #expect(json(req.body).keys.contains("roundType"))
    }

    @Test func pushRegistrationBody() async throws {
        StubProtocol.reset(status: 200, body: #"{"ok":true}"#)
        try await client().registerPush(token: "abc123", environment: .sandbox, alertsEnabled: false)
        let req = try #require(StubProtocol.last)
        #expect(req.method == "POST")
        #expect(req.path == "/api/push/register")
        let body = json(req.body)
        #expect(body["token"] as? String == "abc123")
        #expect(body["env"] as? String == "sandbox")
        #expect(body["platform"] as? String == "ios")
        #expect(body["alertsEnabled"] as? Bool == false)
    }

    @Test func signedOutMeIsNil() async throws {
        StubProtocol.reset(status: 200, body: #"{"user":null}"#)
        let me = try await client().me()
        #expect(me == nil)
        #expect(StubProtocol.last?.path == "/api/me")
    }
}

@Test func displayNameFallsBackToEmail() throws {
    let data = Data(#"{"id":"u1","email":"casey.golfer@example.com"}"#.utf8)
    let user = try JSONDecoder().decode(User.self, from: data)
    #expect(user.displayName == "casey.golfer")
    #expect(user.handicap_index == nil)
    var named = user; named.full_name = "Casey G"
    #expect(named.displayName == "Casey G")
}

@Test func signInCallbackIgnoresEmptyToken() {
    let api = APIClient(tokens: TokenStore(service: "golf.milesgrant.tests.\(UUID().uuidString)"))
    #expect(!api.completeSignIn(callback: URL(string: "milesgrant://auth?token=")!))
    #expect(!api.completeSignIn(callback: URL(string: "milesgrant://auth?other=1")!))
    #expect(api.signInURL(provider: "apple").query == "native=1")
}
