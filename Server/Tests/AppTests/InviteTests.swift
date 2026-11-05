import FantasyCore
import Testing
import VaporTesting
@testable import App

@Suite("Invites")
struct InviteTests {
    @Test("Anyone logged in can preview a league by invite code, without seeing members or the code")
    func preview() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let friend = try await app.signup("friend")
            let league = try await app.createLeague(as: commish, name: "Office Pool", settings: .defaults(teamCount: 8))
            let code = try #require(league.inviteCode)

            try await app.testing().test(.GET, "invites/\(code)", beforeRequest: { $0.authorize(friend) }) { res in
                #expect(res.status == .ok)
                let preview = try res.content.decode(InvitePreviewResponse.self)
                #expect(preview.leagueID == league.id)
                #expect(preview.name == "Office Pool")
                #expect(preview.commissionerUsername == "commish")
                #expect(preview.teamCount == 1)
                #expect(preview.settings.teamCount == 8)
                #expect(preview.canJoin)
                #expect(!res.body.string.contains(code))
            }
        }
    }

    @Test("Codes work in lowercase and with surrounding spaces")
    func normalizedCode() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let friend = try await app.signup("friend")
            let league = try await app.createLeague(as: commish)
            let code = try #require(league.inviteCode)
            let typed = " \(code.lowercased()) ".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""

            try await app.testing().test(.GET, "invites/\(typed)", beforeRequest: { $0.authorize(friend) }) { res in
                #expect(res.status == .ok)
            }
        }
    }

    @Test("An unknown code is a 404 with a friendly message and the invalid_invite code")
    func invalidCode() async throws {
        try await withTestApp { app in
            let friend = try await app.signup("friend")
            try await app.testing().test(.GET, "invites/NOPE2345", beforeRequest: { $0.authorize(friend) }) { res in
                #expect(res.status == .notFound)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.code == APIErrorCode.invalidInvite)
                #expect(error.reason.contains("isn't valid"))
            }
        }
    }

    @Test("Joining by code adds a team and makes the league visible to the new member")
    func join() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let friend = try await app.signup("friend")
            let league = try await app.createLeague(as: commish)

            let joined = try await app.join(league, as: friend, teamName: "Friend's Five")
            #expect(joined.teams.map(\.name) == ["commish's team", "Friend's Five"])

            try await app.testing().test(.GET, "leagues/\(league.id)", beforeRequest: { $0.authorize(friend) }) { res in
                #expect(res.status == .ok)
            }
        }
    }

    @Test("Joining twice or joining a full league is a 409, and the preview says it can't be joined")
    func joinRejected() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let second = try await app.signup("second")
            let third = try await app.signup("third")
            let league = try await app.createLeague(as: commish, settings: .defaults(teamCount: 2))
            let code = try #require(league.inviteCode)
            try await app.join(league, as: second)

            for (user, expected) in [(second, "already have a team"), (third, "full")] {
                try await app.testing().test(.POST, "invites/\(code)/join", beforeRequest: { req in
                    req.authorize(user)
                    try req.content.encode(JoinLeagueRequest(teamName: "Again"))
                }) { res in
                    #expect(res.status == .conflict)
                    #expect(res.body.string.contains(expected))
                }
            }
            try await app.testing().test(.GET, "invites/\(code)", beforeRequest: { $0.authorize(third) }) { res in
                let decoded = try res.content.decode(InvitePreviewResponse.self)
                #expect(!decoded.canJoin)
            }
        }
    }

    @Test("Nobody can join once the draft has started")
    func joinAfterDraftStarts() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let late = try await app.signup("late")
            let league = try await app.createLeague(as: commish)
            let code = try #require(league.inviteCode)
            try await setStatus(.drafting, league: league.id, on: app.db)

            try await app.testing().test(.POST, "invites/\(code)/join", beforeRequest: { req in
                req.authorize(late)
                try req.content.encode(JoinLeagueRequest(teamName: "Late"))
            }) { res in
                #expect(res.status == .conflict)
            }
        }
    }

    @Test("Invite routes require a login")
    func requiresLogin() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let league = try await app.createLeague(as: commish)
            let code = try #require(league.inviteCode)
            try await app.testing().test(.GET, "invites/\(code)") { res in
                #expect(res.status == .unauthorized)
            }
        }
    }
}
