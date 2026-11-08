import FantasyCore
import Foundation
import Testing
@testable import FantasyMadness

@Suite("API client")
struct APIClientTests {
    @Test("Decodes a response, including ISO 8601 dates")
    func decodes() async throws {
        let server = StubServer { _ in .json(200, ServerJSON.auth()) }
        let auth = try await server.client().send(.login(LoginRequest(username: "eddie", password: "password123")))
        #expect(auth.token == "token-123")
        #expect(auth.user == UserResponse(id: ServerJSON.userID, username: "eddie"))
        #expect(auth.expiresAt == Date(timeIntervalSince1970: 1_805_544_000))
    }

    @Test("Sends the method, path, JSON body, and login token")
    func request() async throws {
        let server = StubServer { _ in .json(201, ServerJSON.auth()) }
        _ = try await server.client(token: "abc").send(.signup(SignupRequest(username: "eddie", password: "password123")))

        let request = try #require(server.received.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/auth/signup")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer abc")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try JSONDecoder().decode(SignupRequest.self, from: try #require(request.httpBody))
        #expect(body == SignupRequest(username: "eddie", password: "password123"))
    }

    @Test("No token means no Authorization header")
    func noToken() async throws {
        let server = StubServer { _ in .json(200, ServerJSON.user()) }
        _ = try await server.client().send(.me)
        #expect(server.received.first?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("Server errors carry the friendly reason and details")
    func serverError() async throws {
        let server = StubServer { _ in .json(400, ServerJSON.error("Those settings aren't allowed.", code: "invalid_settings", details: ["Roster size must be 5–15."])) }
        let error = await #expect(throws: APIClientError.self) {
            _ = try await server.client(token: "abc").send(.me)
        }
        #expect(error?.message == "Those settings aren't allowed.\nRoster size must be 5–15.")
        #expect(error?.code == APIErrorCode.invalidSettings)
    }

    @Test("A 401 is unauthorized, with the server's reason")
    func unauthorized() async throws {
        let server = StubServer { _ in .json(401, ServerJSON.error("Invalid username or password.")) }
        let error = await #expect(throws: APIClientError.self) {
            _ = try await server.client().send(.login(LoginRequest(username: "eddie", password: "wrong")))
        }
        #expect(error == .unauthorized(reason: "Invalid username or password."))
    }

    @Test("An error without the usual body still gets a message")
    func plainError() async throws {
        let server = StubServer { _ in .json(500, "Internal Server Error") }
        let error = await #expect(throws: APIClientError.self) { _ = try await server.client().send(.me) }
        #expect(error?.message == "The server had a problem (500). Try again.")
    }

    @Test("No answer from the server says which address was tried")
    func unreachable() async throws {
        let server = StubServer()
        let error = await #expect(throws: APIClientError.self) { _ = try await server.client().send(.me) }
        #expect(error == .unreachable(server: server.baseURL.absoluteString))
        #expect(await server.client().checkConnection() == false)
    }

    @Test("A body the app can't read is invalidResponse")
    func unreadable() async throws {
        let server = StubServer { _ in .json(200, #"{"nope":true}"#) }
        let error = await #expect(throws: APIClientError.self) { _ = try await server.client().send(.me) }
        #expect(error == .invalidResponse)
    }

    @Test("Any HTTP answer counts as a working connection, even 404")
    func connection() async throws {
        let server = StubServer { _ in .json(404, ServerJSON.error("No tournament has been loaded yet.", code: "no_tournament")) }
        #expect(await server.client().checkConnection())
    }

    @Test("204 No Content decodes as NoContent")
    func noContent() async throws {
        let server = StubServer { _ in StubServer.Reply(status: 204, body: Data()) }
        _ = try await server.client().send(Endpoint<NoContent>(.delete, "leagues/x/waiver-claims/y"))
        #expect(server.received.first?.httpMethod == "DELETE")
    }
}
