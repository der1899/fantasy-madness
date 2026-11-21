import FantasyCore
import Testing
import VaporTesting
@testable import App

@Suite("Error responses and logging")
struct ErrorTests {
    @Test("Invalid settings get a friendly reason, one message per problem, and the invalid_settings code")
    func invalidSettingsResponse() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("commish")
            var settings = LeagueSettings(teamCount: 20, rosterSize: 10)
            settings.unlockDelayMinutes = 999

            try await app.testing().test(.POST, "leagues", beforeRequest: { req in
                req.authorize(auth)
                try req.content.encode(CreateLeagueRequest(name: "League", teamName: "Team", settings: settings))
            }) { res in
                #expect(res.status == .badRequest)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.error)
                #expect(error.code == APIErrorCode.invalidSettings)
                #expect(error.reason == "Some league settings need fixing.")
                #expect(error.details == [
                    LeagueSettingsError.rosterTooLarge(rosterSize: 10, maximum: 6).message,
                    LeagueSettingsError.unlockDelayOutOfRange(999).message,
                ])
                // Technical names stay out of what users see.
                #expect(!res.body.string.contains("rosterTooLarge"))
            }
        }
    }

    @Test("The server log gets the raw settings errors, the user, and the request")
    func invalidSettingsLogged() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("commish")
            let logs = CapturedLogs()
            app.captureLogs(into: logs)

            try await app.testing().test(.POST, "leagues", beforeRequest: { req in
                req.authorize(auth)
                try req.content.encode(CreateLeagueRequest(name: "League", teamName: "Team", settings: LeagueSettings(teamCount: 20, rosterSize: 10)))
            })

            let entry = try #require(logs.entries.first { $0.message.contains("LeagueSettingsError") })
            #expect(entry.level == .warning)
            #expect(entry.message.contains("rosterTooLarge(rosterSize: 10, maximum: 6)"))
            #expect(entry.metadata["user"] == "\(auth.user.id.uuidString)")
            #expect(entry.metadata["status"] == "400")
            #expect(entry.metadata["url"] == "/leagues")
        }
    }

    @Test("Ordinary errors keep their message in the same JSON shape")
    func abortErrors() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "me") { res in
                #expect(res.status == .unauthorized)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.error)
                #expect(error.code == nil)
                #expect(error.details.isEmpty)
            }
        }
    }

    @Test("Vapor's own errors reach users as plain messages; the log keeps the original")
    func frameworkErrors() async throws {
        try await withTestApp { app in
            let logs = CapturedLogs()
            app.captureLogs(into: logs)

            // No login token: Vapor says "UserToken not authenticated."
            try await app.testing().test(.GET, "me") { res in
                #expect(res.status == .unauthorized)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.reason == "You've been signed out. Please sign in again.")
                #expect(!res.body.string.contains("UserToken"))
            }
            #expect(logs.entries.contains { $0.message.contains("UserToken not authenticated") })

            // A body missing a field: Vapor describes the decoding error.
            try await app.testing().test(.POST, "auth/signup", beforeRequest: { req in
                try req.content.encode(["username": "commish"])
            }) { res in
                #expect(res.status == .badRequest)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.reason.hasPrefix("The server couldn't understand that request."))
                #expect(!res.body.string.contains("password"))
            }

            // An unknown route: Vapor says "Not Found".
            try await app.testing().test(.GET, "no-such-route") { res in
                #expect(res.status == .notFound)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.reason == "We couldn't find what you were looking for.")
            }
        }
    }

    @Test("A token for an account that no longer exists signs the user out with a plain message")
    func tokenForMissingAccount() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("commish")
            let user = try #require(try await User.find(auth.user.id, on: app.db))
            try await user.delete(on: app.db)

            try await app.testing().test(.GET, "me", beforeRequest: { $0.authorize(auth) }) { res in
                #expect(res.status == .unauthorized)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.reason == "You've been signed out. Please sign in again.")
            }
        }
    }

    @Test("The server's own messages are sent as written")
    func ownMessages() async throws {
        try await withTestApp { app in
            _ = try await app.signup("commish")
            try await app.testing().test(.POST, "auth/signup", beforeRequest: { req in
                try req.content.encode(SignupRequest(username: "commish", password: "password123"))
            }) { res in
                #expect(res.status == .conflict)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.reason == "That username is taken.")
            }
        }
    }

    @Test("Unexpected errors show a generic message but are logged in full")
    func unexpectedErrors() async throws {
        struct DatabaseExploded: Error, CustomStringConvertible {
            var description: String { "DatabaseExploded: table users is on fire" }
        }

        try await withTestApp { app in
            app.get("boom") { _ -> String in throw DatabaseExploded() }
            let logs = CapturedLogs()
            app.captureLogs(into: logs)

            try await app.testing().test(.GET, "boom") { res in
                #expect(res.status == .internalServerError)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.reason == "Something went wrong. Please try again.")
                #expect(!res.body.string.contains("on fire"))
            }

            let entry = try #require(logs.entries.first { $0.message.contains("on fire") })
            #expect(entry.level == .error)
        }
    }
}
