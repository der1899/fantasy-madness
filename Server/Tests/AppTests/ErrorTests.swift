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
