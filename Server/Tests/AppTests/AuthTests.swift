import FantasyCore
import Fluent
import Testing
import VaporTesting
@testable import App

@Suite("Auth")
struct AuthTests {
    @Test("The health check responds")
    func health() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "health") { res in
                #expect(res.status == .ok)
                #expect(res.body.string == "ok")
            }
        }
    }

    @Test("Signing up returns a working token, and usernames are lowercased")
    func signup() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("Eddie_1")
            #expect(auth.user.username == "eddie_1")
            #expect(auth.expiresAt > Date().addingTimeInterval(6 * 24 * 60 * 60))

            try await app.testing().test(.GET, "me", beforeRequest: { $0.authorize(auth) }) { res in
                #expect(res.status == .ok)
                let decoded = try res.content.decode(UserResponse.self)
                #expect(decoded == auth.user)
            }
        }
    }

    @Test("Passwords are stored as bcrypt hashes, never as plain text")
    func passwordHashed() async throws {
        try await withTestApp { app in
            _ = try await app.signup("hasher", password: "supersecret")
            let user = try #require(try await User.query(on: app.db).filter(\.$username == "hasher").first())
            #expect(user.passwordHash != "supersecret")
            #expect(user.passwordHash.hasPrefix("$2"))
        }
    }

    @Test("A taken username is rejected, ignoring case")
    func duplicateUsername() async throws {
        try await withTestApp { app in
            _ = try await app.signup("taken")
            try await app.testing().test(.POST, "auth/signup", beforeRequest: { req in
                try req.content.encode(SignupRequest(username: "TAKEN", password: "password123"))
            }) { res in
                #expect(res.status == .conflict)
            }
        }
    }

    @Test("Invalid usernames and short passwords are rejected", arguments: [
        ("ab", "password123"),
        (String(repeating: "a", count: 31), "password123"),
        ("has space", "password123"),
        ("emoji🏀", "password123"),
        ("goodname", "short"),
    ])
    func invalidSignup(username: String, password: String) async throws {
        try await withTestApp { app in
            try await app.testing().test(.POST, "auth/signup", beforeRequest: { req in
                try req.content.encode(SignupRequest(username: username, password: password))
            }) { res in
                #expect(res.status == .badRequest)
            }
        }
    }

    @Test("Logging in returns a token; wrong passwords and unknown users get the same 401")
    func login() async throws {
        try await withTestApp { app in
            let signedUp = try await app.signup("player", password: "password123")

            try await app.testing().test(.POST, "auth/login", beforeRequest: { req in
                try req.content.encode(LoginRequest(username: "Player", password: "password123"))
            }) { res in
                #expect(res.status == .ok)
                let decoded = try res.content.decode(AuthResponse.self)
                #expect(decoded.user == signedUp.user)
            }

            var reasons: [String] = []
            for (username, password) in [("player", "wrongpassword"), ("nobody", "password123")] {
                try await app.testing().test(.POST, "auth/login", beforeRequest: { req in
                    try req.content.encode(LoginRequest(username: username, password: password))
                }) { res in
                    #expect(res.status == .unauthorized)
                    reasons.append(try res.content.decode(APIErrorResponse.self).reason)
                }
            }
            #expect(reasons.count == 2)
            #expect(reasons[0] == reasons[1])
        }
    }

    @Test("Protected routes reject missing, invalid, and expired tokens")
    func badTokens() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("expired")
            let expired = UserToken(userID: auth.user.id, issuedAt: Date().addingTimeInterval(-8 * 24 * 60 * 60))
            let expiredToken = try await app.jwt.keys.sign(expired)

            for token in [nil, "not-a-token", expiredToken] {
                try await app.testing().test(.GET, "me", beforeRequest: { req in
                    if let token { req.headers.bearerAuthorization = BearerAuthorization(token: token) }
                }) { res in
                    #expect(res.status == .unauthorized)
                }
            }
        }
    }
}
