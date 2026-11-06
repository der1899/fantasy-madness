import FantasyCore
import Testing
import VaporTesting
@testable import App

/// A whole league through the server, using only API calls (no database
/// access), checking the rules hold after every round.
@Suite("End to end, through the API")
struct EndToEndTests {
    /// Sends a request and decodes the response, expecting `status`.
    @discardableResult
    func call<Response: Decodable>(
        _ app: Application, _ method: HTTPMethod, _ path: String, as auth: AuthResponse,
        body: (any Content)? = nil, expect status: HTTPStatus = .ok, decode: Response.Type = Response.self
    ) async throws -> Response? {
        var result: Response?
        try await app.testing().test(method, path, beforeRequest: { req in
            req.authorize(auth)
            if let body { try req.content.encode(body) }
        }) { res in
            #expect(res.status == status, "\(method) \(path): \(res.body.string)")
            if res.status == status, Response.self != Empty.self { result = try res.content.decode(Response.self) }
        }
        return result
    }

    struct Empty: Decodable {}

    @Test("Sign up, invite, draft, make moves, play the tournament, and finish with valid rosters and a champion")
    func wholeSeason() async throws {
        try await withTestApp { app in
            // Accounts and league.
            let commish = try await app.signup("commish")
            let friend = try await app.signup("friend")
            let created = try await app.createLeague(as: commish, name: "End to End", settings: .defaults(teamCount: 6))
            let code = try #require(created.inviteCode)
            try await call(app, .POST, "invites/\(code)/join", as: friend, body: JoinLeagueRequest(teamName: "Friend's Five"), decode: LeagueResponse.self)
            let league = try #require(try await call(app, .POST, "leagues/\(created.id)/cpu-teams", as: commish, decode: LeagueResponse.self))
            #expect(league.teams.count == 6)
            let base = "leagues/\(league.id)"
            let humans = [commish.user.id: commish, friend.user.id: friend]

            // Tournament and draft. People pick the best available player who fits.
            try await app.startSimulation(as: commish, seed: 2027)
            var draft = try #require(try await call(app, .POST, "\(base)/draft/start", as: commish, decode: DraftResponse.self))
            while let slot = draft.currentPick {
                let owner = try #require(draft.teams.first { $0.id == slot.teamID }?.ownerUserID)
                let user = try #require(humans[owner])
                let available = try #require(try await call(app, .GET, "\(base)/players?available=true&limit=40", as: user, decode: PlayerListResponse.self))
                var picked = false
                for player in available.players where !picked {
                    var status = HTTPStatus.ok
                    try await app.testing().test(.POST, "\(base)/draft/picks", beforeRequest: { req in
                        req.authorize(user)
                        try req.content.encode(MakePickRequest(playerID: player.id))
                    }) { res in
                        status = res.status
                        if res.status == .ok { draft = try res.content.decode(DraftResponse.self) }
                    }
                    picked = status == .ok
                }
                #expect(picked, "No available player fit pick \(slot.overall)")
                if !picked { return }
            }
            #expect(draft.status == .active)
            #expect(draft.picks.count == 60)

            // Before tip-off: an instant drop-and-add and ranked waiver claims.
            let myTeamID = try #require(draft.teams.first { $0.ownerUserID == commish.user.id }?.id)
            let friendTeamID = try #require(draft.teams.first { $0.ownerUserID == friend.user.id }?.id)
            let myTeam = try #require(try await call(app, .GET, "\(base)/teams/\(myTeamID)", as: commish, decode: TeamDetailResponse.self))
            let freeAgents = try #require(try await call(app, .GET, "\(base)/players?available=true&limit=10", as: commish, decode: PlayerListResponse.self))
            let benchDrop = try #require(myTeam.players.last { $0.starterIndex == nil })
            try await call(app, .POST, "\(base)/teams/\(myTeamID)/add", as: commish,
                           body: AddPlayerRequest(playerID: freeAgents.players[0].id, dropPlayerID: benchDrop.player.id), decode: TeamDetailResponse.self)

            let friendTeam = try #require(try await call(app, .GET, "\(base)/teams/\(friendTeamID)", as: friend, decode: TeamDetailResponse.self))
            let friendBench = friendTeam.players.filter { $0.starterIndex == nil }
            var claimIDs: [UUID] = []
            for (index, target) in freeAgents.players[1...2].enumerated() {
                let claim = try #require(try await call(app, .POST, "\(base)/waiver-claims", as: friend,
                                                        body: AddPlayerRequest(playerID: target.id, dropPlayerID: friendBench[index].player.id),
                                                        expect: .created, decode: WaiverClaimResponse.self))
                claimIDs.append(claim.id)
            }
            try await call(app, .PUT, "\(base)/waiver-claims/order", as: friend, body: ClaimOrderRequest(claimIDs: claimIDs.reversed()), decode: [WaiverClaimResponse].self)

            // Play the tournament one round at a time, checking the rules after each.
            var rounds = 0
            while true {
                let status = try #require(try await call(app, .GET, "admin/sim", as: commish, decode: SimulationStatusResponse.self))
                guard status.currentRound != nil else { break }
                try await call(app, .POST, "admin/sim/advance", as: commish, body: AdvanceSimulationRequest(mode: .endOfRound), decode: SimulationStatusResponse.self)
                rounds += 1
                try await checkRules(app, base: base, teams: draft.teams.map(\.id), as: commish)
                // Every claim is decided once a round has unlocked.
                let pending = try #require(try await call(app, .GET, "\(base)/waiver-claims", as: friend, decode: [WaiverClaimResponse].self))
                #expect(pending.isEmpty)
            }
            #expect(rounds == 7)

            // Final standings.
            let final = try #require(try await call(app, .GET, "\(base)/standings", as: friend, decode: StandingsResponse.self))
            #expect(final.status == .complete)
            #expect(!final.champions.isEmpty)
            #expect(final.champions == final.rows.filter { $0.rank == 1 }.map(\.team.id))
            #expect(final.rows.first.map { $0.starterPoints > 0 } == true)

            // Rosters are frozen.
            try await call(app, .POST, "\(base)/teams/\(myTeamID)/drop", as: commish,
                           body: DropPlayerRequest(playerID: freeAgents.players[0].id), expect: .conflict, decode: Empty.self)
        }
    }

    /// The rules hold for every team, as seen through the API.
    func checkRules(_ app: Application, base: String, teams: [UUID], as auth: AuthResponse) async throws {
        var seen = Set<UUID>()
        for teamID in teams {
            let team = try #require(try await call(app, .GET, "\(base)/teams/\(teamID)", as: auth, decode: TeamDetailResponse.self))
            #expect(team.players.count <= 10)
            #expect(team.players.count(where: { $0.starterIndex == nil }) <= 5)
            // Each starting spot holds at most one player, who can play it.
            let starters = team.players.compactMap { player in player.starterIndex.map { ($0, player.player.position) } }
            #expect(Set(starters.map(\.0)).count == starters.count)
            #expect(starters.allSatisfy { $1.canFill(team.starterPositions[$0]) })
            for player in team.players {
                #expect(seen.insert(player.player.id).inserted, "\(player.player.name) is on two teams")
            }
        }
        let standings = try #require(try await call(app, .GET, "\(base)/standings", as: auth, decode: StandingsResponse.self))
        for row in standings.rows {
            #expect(row.starterPoints == row.pointsByRound.reduce(0) { $0 + $1.starterPoints })
        }
    }
}
