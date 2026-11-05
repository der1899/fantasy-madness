import FantasyCore
import Fluent
import Testing
import VaporTesting
@testable import App

@Suite("Leagues")
struct LeagueTests {
    // MARK: Create, list, show

    @Test("Creating a league makes the creator commissioner with the first team, using default settings")
    func create() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("commish")
            let league = try await app.createLeague(as: auth)

            #expect(league.status == .setup)
            #expect(league.commissionerUserID == auth.user.id)
            #expect(league.settings == .defaults(teamCount: 10))
            #expect(league.teams.count == 1)
            #expect(league.teams.first?.ownerUserID == auth.user.id)
            #expect(league.teams.first?.isCPU == false)
            #expect(league.teams.first?.draftPosition == nil)
        }
    }

    @Test("Invalid settings and blank names are rejected")
    func createInvalid() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("commish")
            let bad = [
                CreateLeagueRequest(name: "Too big", teamName: "Team", settings: LeagueSettings(teamCount: 64, rosterSize: 10)),
                CreateLeagueRequest(name: "   ", teamName: "Team"),
                CreateLeagueRequest(name: "League", teamName: ""),
            ]
            for body in bad {
                try await app.testing().test(.POST, "leagues", beforeRequest: { req in
                    req.authorize(auth)
                    try req.content.encode(body)
                }) { res in
                    #expect(res.status == .badRequest)
                }
            }
        }
    }

    @Test("Listing shows only leagues the user has a team in")
    func list() async throws {
        try await withTestApp { app in
            let alice = try await app.signup("alice")
            let bob = try await app.signup("bob")
            let alicesLeague = try await app.createLeague(as: alice, name: "Alice's")
            _ = try await app.createLeague(as: bob, name: "Bob's")

            try await app.testing().test(.GET, "leagues", beforeRequest: { $0.authorize(alice) }) { res in
                #expect(res.status == .ok)
                let decoded = try res.content.decode([LeagueResponse].self)
                #expect(decoded.map(\.id) == [alicesLeague.id])
            }
        }
    }

    @Test("Viewing a league that doesn't exist is a 404")
    func showMissing() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("viewer")
            try await app.testing().test(.GET, "leagues/\(UUID())", beforeRequest: { $0.authorize(auth) }) { res in
                #expect(res.status == .notFound)
            }
        }
    }

    @Test("League routes require a login")
    func requiresLogin() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "leagues") { res in
                #expect(res.status == .unauthorized)
            }
        }
    }

    @Test("Only members can view a league; others get the same 404 as a missing league")
    func showMembersOnly() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let member = try await app.signup("member")
            let outsider = try await app.signup("outsider")
            let league = try await app.createLeague(as: commish)
            try await app.join(league, as: member)

            for user in [commish, member] {
                try await app.testing().test(.GET, "leagues/\(league.id)", beforeRequest: { $0.authorize(user) }) { res in
                    #expect(res.status == .ok)
                }
            }
            try await app.testing().test(.GET, "leagues/\(league.id)", beforeRequest: { $0.authorize(outsider) }) { res in
                #expect(res.status == .notFound)
            }
        }
    }

    @Test("Only the commissioner gets the invite code, in every league response")
    func inviteCodeCommissionerOnly() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let member = try await app.signup("member")
            let league = try await app.createLeague(as: commish)
            #expect(league.inviteCode != nil)

            let joined = try await app.join(league, as: member)
            #expect(joined.inviteCode == nil)

            for (user, expected) in [(commish, league.inviteCode), (member, nil)] {
                try await app.testing().test(.GET, "leagues/\(league.id)", beforeRequest: { $0.authorize(user) }) { res in
                    let decoded = try res.content.decode(LeagueResponse.self)
                    #expect(decoded.inviteCode == expected)
                }
                try await app.testing().test(.GET, "leagues", beforeRequest: { $0.authorize(user) }) { res in
                    let decoded = try res.content.decode([LeagueResponse].self)
                    #expect(decoded.map(\.inviteCode) == [expected])
                }
            }
        }
    }

    // MARK: Invite code

    @Test("The commissioner can replace the invite code, and the old one stops working")
    func replaceInviteCode() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let friend = try await app.signup("friend")
            let league = try await app.createLeague(as: commish)

            let oldCode = try #require(league.inviteCode)
            var newCode = ""
            try await app.testing().test(.POST, "leagues/\(league.id)/invite-code", beforeRequest: { $0.authorize(commish) }) { res in
                #expect(res.status == .ok)
                newCode = try res.content.decode(LeagueResponse.self).inviteCode ?? ""
            }
            #expect(newCode != oldCode)
            #expect(newCode.count == InviteCode.length)

            try await app.testing().test(.GET, "invites/\(oldCode)", beforeRequest: { $0.authorize(friend) }) { res in
                #expect(res.status == .notFound)
            }
            try await app.testing().test(.GET, "invites/\(newCode)", beforeRequest: { $0.authorize(friend) }) { res in
                #expect(res.status == .ok)
            }
        }
    }

    @Test("Only the commissioner can replace the invite code")
    func replaceInviteCodeForbidden() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let member = try await app.signup("member")
            let league = try await app.createLeague(as: commish)
            try await app.join(league, as: member)

            try await app.testing().test(.POST, "leagues/\(league.id)/invite-code", beforeRequest: { $0.authorize(member) }) { res in
                #expect(res.status == .forbidden)
            }
        }
    }

    // MARK: Settings

    @Test("The commissioner can change settings during setup")
    func updateSettings() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let league = try await app.createLeague(as: commish)
            var settings = league.settings
            settings.seedMultiplier.value = 1
            settings.pickTimer = .seconds30

            try await app.testing().test(.PATCH, "leagues/\(league.id)/settings", beforeRequest: { req in
                req.authorize(commish)
                try req.content.encode(UpdateSettingsRequest(settings: settings))
            }) { res in
                #expect(res.status == .ok)
                let decoded = try res.content.decode(LeagueResponse.self)
                #expect(decoded.settings == settings)
            }
        }
    }

    @Test("Settings changes are rejected for non-commissioners, bad settings, and after the draft starts")
    func updateSettingsRejected() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let member = try await app.signup("member")
            let league = try await app.createLeague(as: commish)
            try await app.join(league, as: member)

            let cases: [(AuthResponse, LeagueSettings, HTTPStatus)] = [
                (member, .defaults(teamCount: 12), .forbidden),
                (commish, LeagueSettings(teamCount: 20, rosterSize: 10), .badRequest),
                ]
            for (user, settings, status) in cases {
                try await app.testing().test(.PATCH, "leagues/\(league.id)/settings", beforeRequest: { req in
                    req.authorize(user)
                    try req.content.encode(UpdateSettingsRequest(settings: settings))
                }) { res in
                    #expect(res.status == status)
                }
            }

            try await setStatus(.drafting, league: league.id, on: app.db)
            try await app.testing().test(.PATCH, "leagues/\(league.id)/settings", beforeRequest: { req in
                req.authorize(commish)
                try req.content.encode(UpdateSettingsRequest(settings: .defaults(teamCount: 12)))
            }) { res in
                #expect(res.status == .conflict)
            }
        }
    }

    @Test("The team count can't drop below the teams already in the league")
    func teamCountBelowMembers() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let league = try await app.createLeague(as: commish, settings: .defaults(teamCount: 4))
            try await app.testing().test(.POST, "leagues/\(league.id)/cpu-teams", beforeRequest: { $0.authorize(commish) })

            try await app.testing().test(.PATCH, "leagues/\(league.id)/settings", beforeRequest: { req in
                req.authorize(commish)
                try req.content.encode(UpdateSettingsRequest(settings: .defaults(teamCount: 3)))
            }) { res in
                #expect(res.status == .badRequest)
                #expect(res.body.string.contains("already has 4 teams"))
            }
        }
    }

    // MARK: CPU teams

    @Test("The commissioner can fill open spots with CPU teams; doing it again changes nothing")
    func cpuTeams() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let league = try await app.createLeague(as: commish, settings: .defaults(teamCount: 4))

            for _ in 0..<2 {
                try await app.testing().test(.POST, "leagues/\(league.id)/cpu-teams", beforeRequest: { $0.authorize(commish) }) { res in
                    #expect(res.status == .ok)
                    let filled = try res.content.decode(LeagueResponse.self)
                    #expect(filled.teams.map(\.name) == ["commish's team", "CPU 1", "CPU 2", "CPU 3"])
                    #expect(filled.teams.map(\.isCPU) == [false, true, true, true])
                }
            }
        }
    }

    @Test("Only the commissioner can add CPU teams")
    func cpuTeamsForbidden() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let member = try await app.signup("member")
            let league = try await app.createLeague(as: commish)
            try await app.join(league, as: member)

            try await app.testing().test(.POST, "leagues/\(league.id)/cpu-teams", beforeRequest: { $0.authorize(member) }) { res in
                #expect(res.status == .forbidden)
            }
        }
    }
}
