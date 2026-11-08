import FantasyCore
import Foundation
import Testing
@testable import FantasyMadness

@MainActor
@Suite("Session: signing in and out")
struct SessionTests {
    /// A session pointed at `server`, with its own token store and settings.
    func session(_ server: StubServer, token: String? = nil) -> (Session, InMemoryTokenStore) {
        let tokens = InMemoryTokenStore(token: token)
        let defaults = UserDefaults(suiteName: "SessionTests-\(UUID().uuidString)") ?? .standard
        defaults.set(server.baseURL.absoluteString, forKey: "serverURL")
        return (Session(tokens: tokens, defaults: defaults, urlSession: StubServer.urlSession), tokens)
    }

    @Test("Signing in saves the token and shows the user")
    func signIn() async throws {
        let server = StubServer { _ in .json(200, ServerJSON.auth()) }
        let (session, tokens) = session(server)
        #expect(session.state == .signedOut)

        try await session.signIn(username: "eddie", password: "password123")
        #expect(session.state == .signedIn(UserResponse(id: ServerJSON.userID, username: "eddie")))
        #expect(tokens.token == "token-123")
        #expect(session.api.token == "token-123")
    }

    @Test("Signing up works the same way")
    func signUp() async throws {
        let server = StubServer { _ in .json(201, ServerJSON.auth(username: "newbie")) }
        let (session, tokens) = session(server)
        try await session.signUp(username: "newbie", password: "password123")
        #expect(session.user?.username == "newbie")
        #expect(tokens.token == "token-123")
        #expect(server.received.first?.url?.path() == "/auth/signup")
    }

    @Test("A failed sign-in leaves the user signed out with no token")
    func badPassword() async throws {
        let server = StubServer { _ in .json(401, ServerJSON.error("Invalid username or password.")) }
        let (session, tokens) = session(server)
        await #expect(throws: APIClientError.unauthorized(reason: "Invalid username or password.")) {
            try await session.signIn(username: "eddie", password: "wrong")
        }
        #expect(session.state == .signedOut)
        #expect(tokens.token == nil)
    }

    @Test("At launch, a saved token that still works signs straight in")
    func restore() async throws {
        let server = StubServer { _ in .json(200, ServerJSON.user()) }
        let (session, _) = session(server, token: "saved")
        #expect(session.state == .restoring)
        await session.restore()
        #expect(session.user?.username == "eddie")
        #expect(server.received.first?.value(forHTTPHeaderField: "Authorization") == "Bearer saved")
    }

    @Test("At launch, an expired token is cleared, with a notice")
    func restoreExpired() async throws {
        let server = StubServer { _ in .json(401, ServerJSON.error("Unauthorized")) }
        let (session, tokens) = session(server, token: "old")
        await session.restore()
        #expect(session.state == .signedOut)
        #expect(tokens.token == nil)
        #expect(session.notice == "Your sign-in expired. Please sign in again.")
    }

    @Test("At launch, an unreachable server keeps the token so Retry can sign in")
    func restoreUnreachable() async throws {
        let server = StubServer()
        let (session, tokens) = session(server, token: "saved")
        await session.restore()
        guard case .restoreFailed(let message) = session.state else {
            Issue.record("Expected restoreFailed, got \(session.state)")
            return
        }
        #expect(message.contains(server.baseURL.absoluteString))
        #expect(tokens.token == "saved")

        server.reply { _ in .json(200, ServerJSON.user()) }
        await session.restore()
        #expect(session.user != nil)
    }

    @Test("A 401 while signed in signs out; other errors don't")
    func expiredWhileSignedIn() async throws {
        let server = StubServer { _ in .json(200, ServerJSON.auth()) }
        let (session, tokens) = session(server)
        try await session.signIn(username: "eddie", password: "password123")

        session.handle(.server(status: 409, APIErrorResponse(reason: "Nope")))
        #expect(session.user != nil)

        session.handle(.unauthorized(reason: "Unauthorized"))
        #expect(session.state == .signedOut)
        #expect(tokens.token == nil)
        #expect(session.notice != nil)
    }

    @Test("Signing out clears the token")
    func signOut() async throws {
        let server = StubServer { _ in .json(200, ServerJSON.auth()) }
        let (session, tokens) = session(server)
        try await session.signIn(username: "eddie", password: "password123")
        session.signOut()
        #expect(session.state == .signedOut)
        #expect(tokens.token == nil)
        #expect(session.api.token == nil)
        #expect(session.notice == nil)
    }

    @Test("Server addresses must be full http or https URLs, and are remembered")
    func serverURL() throws {
        let server = StubServer()
        let (session, _) = session(server)
        #expect(session.setServerURL("localhost:8080") != nil)
        #expect(session.setServerURL("ftp://example.com") != nil)
        #expect(session.setServerURL("  http://192.168.1.20:8080  ") == nil)
        #expect(session.serverURL.absoluteString == "http://192.168.1.20:8080")
    }

    @Test("Sign-up checks match the server's rules", arguments: [
        ("eddie", "password123", 0),
        ("ed", "password123", 1),
        ("eddie roll", "password123", 1),
        ("eddie", "short", 1),
        ("e!", "short", 2),
        ("under_score_9", "12345678", 0),
    ])
    func signupProblems(username: String, password: String, count: Int) {
        #expect(Session.signupProblems(username: username, password: password).count == count)
    }
}
