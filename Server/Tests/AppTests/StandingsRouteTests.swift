import FantasyCore
import Fluent
import Testing
import VaporTesting
@testable import App

@Suite("Standings (RULES.md §11)")
struct StandingsRouteTests {
    /// A commissioner and three CPU teams, drafted, with a loaded tournament.
    func activeLeague(_ app: Application, configure: (inout LeagueSettings) -> Void = { _ in }) async throws -> (AuthResponse, LeagueResponse) {
        let commish = try await app.signup("commish")
        var settings = LeagueSettings.defaults(teamCount: 4)
        configure(&settings)
        let league = try await app.createLeague(as: commish, settings: settings)
        try await app.testing().test(.POST, "leagues/\(league.id)/cpu-teams", beforeRequest: { $0.authorize(commish) })
        try await app.startSimulation(as: commish)
        var draft: DraftResponse?
        try await app.testing().test(.POST, "leagues/\(league.id)/draft/start", beforeRequest: { $0.authorize(commish) }) { res in
            draft = try res.content.decode(DraftResponse.self)
        }
        while draft?.isComplete == false {
            try await app.testing().test(.POST, "leagues/\(league.id)/draft/force-autopick", beforeRequest: { $0.authorize(commish) }) { res in
                draft = try res.content.decode(DraftResponse.self)
            }
        }
        return (commish, league)
    }

    func advance(_ app: Application, as auth: AuthResponse, _ mode: AdvanceSimulationRequest.Mode) async throws {
        try await app.testing().test(.POST, "admin/sim/advance", beforeRequest: { req in
            req.authorize(auth)
            try req.content.encode(AdvanceSimulationRequest(mode: mode))
        }) { res in
            #expect(res.status == .ok)
        }
    }

    func standings(_ app: Application, _ league: LeagueResponse, as auth: AuthResponse) async throws -> StandingsResponse {
        var result: StandingsResponse?
        try await app.testing().test(.GET, "leagues/\(league.id)/standings", beforeRequest: { $0.authorize(auth) }) { res in
            #expect(res.status == .ok)
            result = try res.content.decode(StandingsResponse.self)
        }
        return try #require(result)
    }

    @Test("Before any games, every team ties at zero with its whole roster alive and points projected")
    func beforeGames() async throws {
        try await withTestApp { app in
            let (auth, league) = try await activeLeague(app)
            let s = try await standings(app, league, as: auth)
            #expect(s.rows.count == 4)
            #expect(s.rows.allSatisfy { $0.rank == 1 && $0.starterPoints == 0 && $0.benchPoints == 0 })
            #expect(s.rows.allSatisfy { $0.playersAlive == 10 && $0.projectedPointsRemaining > 0 && $0.pointsByRound.isEmpty })
            #expect(s.champions.isEmpty)
        }
    }

    @Test("Team rounds show each round's lineup and match the standings; player detail shows points by team")
    func teamRounds() async throws {
        try await withTestApp { app in
            let (auth, league) = try await activeLeague(app)
            try await advance(app, as: auth, .endOfRound)  // First Four (not scoring by default)
            try await advance(app, as: auth, .endOfRound)  // Round of 64
            let s = try await standings(app, league, as: auth)

            for row in s.rows {
                var response: TeamRoundsResponse?
                try await app.testing().test(.GET, "leagues/\(league.id)/teams/\(row.team.id)/rounds", beforeRequest: { $0.authorize(auth) }) { res in
                    #expect(res.status == .ok)
                    response = try res.content.decode(TeamRoundsResponse.self)
                }
                let rounds = try #require(response).rounds
                #expect(rounds.map(\.round) == row.pointsByRound.map(\.round))
                for (round, points) in zip(rounds, row.pointsByRound) {
                    #expect(round.starterPoints == points.starterPoints)
                    #expect(round.benchPoints == points.benchPoints)
                    let starters = round.players.filter(\.isStarter)
                    #expect(starters.count <= 5)
                    #expect(round.players.prefix(starters.count).allSatisfy { $0.isStarter })
                    #expect(starters.reduce(0) { $0 + ($1.points ?? 0) } == round.starterPoints)
                }
            }

            // A player's detail shows what he scored for his team.
            let leader = try #require(s.rows.first)
            var rounds: TeamRoundsResponse?
            try await app.testing().test(.GET, "leagues/\(league.id)/teams/\(leader.team.id)/rounds", beforeRequest: { $0.authorize(auth) }) { res in
                rounds = try res.content.decode(TeamRoundsResponse.self)
            }
            let starter = try #require(rounds?.rounds.first?.players.first { $0.isStarter && ($0.points ?? 0) != 0 })
            try await app.testing().test(.GET, "leagues/\(league.id)/players/\(starter.player.id)", beforeRequest: { $0.authorize(auth) }) { res in
                let detail = try res.content.decode(PlayerDetailResponse.self)
                #expect(detail.pointsByTeam.map(\.teamID) == [leader.team.id])
                #expect(detail.pointsByTeam.first?.starterPoints == starter.points)
            }

            try await app.testing().test(.GET, "leagues/\(league.id)/teams/\(UUID())/rounds", beforeRequest: { $0.authorize(auth) }) { res in
                #expect(res.status == .notFound)
            }
        }
    }

    @Test("Game detail: box scores with each player's fantasy team, from rosters before tip-off and lineups after")
    func gameDetail() async throws {
        try await withTestApp { app in
            let (auth, league) = try await activeLeague(app)
            let mine = try #require(league.teams.first)
            func detail(_ gameID: UUID) async throws -> GameDetailResponse {
                var result: GameDetailResponse?
                try await app.testing().test(.GET, "leagues/\(league.id)/games/\(gameID)", beforeRequest: { $0.authorize(auth) }) { res in
                    #expect(res.status == .ok)
                    result = try res.content.decode(GameDetailResponse.self)
                }
                return try #require(result)
            }
            var bracket: BracketResponse?
            try await app.testing().test(.GET, "tournament/bracket", beforeRequest: { $0.authorize(auth) }) { res in
                bracket = try res.content.decode(BracketResponse.self)
            }
            let games = try #require(bracket?.rounds.first { $0.round == .roundOf64 }?.games)

            // Before tip-off: who has each player now, and no stats.
            var roster: TeamDetailResponse?
            try await app.testing().test(.GET, "leagues/\(league.id)/teams/\(mine.id)", beforeRequest: { $0.authorize(auth) }) { res in
                roster = try res.content.decode(TeamDetailResponse.self)
            }
            let myPlayer = try #require(roster?.players.first)
            let game = try #require(games.first { $0.teams.contains { $0.school.id == myPlayer.player.school.id } })
            let before = try await detail(game.id)
            #expect(before.teams.map(\.school.id) == game.teams.map(\.school.id))
            let line = try #require(before.teams.flatMap(\.players).first { $0.player.id == myPlayer.player.id })
            #expect(line.fantasyTeamID == mine.id)
            #expect(line.isStarter == (myPlayer.starterIndex != nil))
            #expect(before.teams.flatMap(\.players).allSatisfy { $0.stats == nil && $0.fantasyPoints == nil })

            // After the game: the tip-off lineups, matching the team's round lineup.
            try await advance(app, as: auth, .endOfRound)  // First Four
            try await advance(app, as: auth, .endOfRound)  // Round of 64
            let after = try await detail(game.id)
            #expect(after.game.status == .final)
            var rounds: TeamRoundsResponse?
            try await app.testing().test(.GET, "leagues/\(league.id)/teams/\(mine.id)/rounds", beforeRequest: { $0.authorize(auth) }) { res in
                rounds = try res.content.decode(TeamRoundsResponse.self)
            }
            let schools = Set(game.teams.map(\.school.id))
            let expected = (rounds?.rounds.first { $0.round == .roundOf64 }?.players ?? []).filter { schools.contains($0.school.id) }
            let mineInGame = after.teams.flatMap(\.players).filter { $0.fantasyTeamID == mine.id }
            #expect(Set(mineInGame.map(\.player.id)) == Set(expected.map(\.player.id)))
            for player in expected {
                let line = try #require(mineInGame.first { $0.player.id == player.player.id })
                #expect(line.isStarter == player.isStarter)
                #expect(line.fantasyPoints == player.points)
            }
            #expect(after.teams.allSatisfy { team in
                zip(team.players, team.players.dropFirst()).allSatisfy { ($0.fantasyPoints ?? 0) >= ($1.fantasyPoints ?? 0) }
            })

            try await app.testing().test(.GET, "leagues/\(league.id)/games/\(UUID())", beforeRequest: { $0.authorize(auth) }) { res in
                #expect(res.status == .notFound)
            }
        }
    }

    @Test("Mid-tournament: totals add up by round, match the scoring rules, and rank in order")
    func midTournament() async throws {
        try await withTestApp { app in
            let (auth, league) = try await activeLeague(app)
            try await advance(app, as: auth, .endOfRound)  // First Four (not scoring by default)
            try await advance(app, as: auth, .endOfRound)  // Round of 64

            let s = try await standings(app, league, as: auth)
            #expect(s.status == .active)
            #expect(s.champions.isEmpty)
            for row in s.rows {
                #expect(row.pointsByRound.map(\.round) == [.roundOf64])
                #expect(row.starterPoints == row.pointsByRound.reduce(0) { $0 + $1.starterPoints })
                #expect(row.benchPoints == row.pointsByRound.reduce(0) { $0 + $1.benchPoints })
            }
            #expect(s.rows.contains { $0.starterPoints > 0 })
            #expect(zip(s.rows, s.rows.dropFirst()).allSatisfy { $0.starterPoints >= $1.starterPoints })

            let record = try await LeagueController.loadLeague(league.id, on: app.db)
            let scores = try await LeagueScores.load(league: record, data: TournamentData.load(on: app.db), on: app.db)
            for row in s.rows {
                #expect(row.starterPoints == scores[row.team.id]?.starterPoints ?? 0)
                #expect(row.benchPoints == scores[row.team.id]?.benchPoints ?? 0)
            }
        }
    }

    @Test("With First Four scoring on, the First Four shows up as a round")
    func firstFourRound() async throws {
        try await withTestApp { app in
            let (auth, league) = try await activeLeague(app) { $0.countsFirstFour = true }
            try await advance(app, as: auth, .endOfRound)
            try await advance(app, as: auth, .endOfRound)
            let rounds = Set(try await standings(app, league, as: auth).rows.flatMap { $0.pointsByRound.map(\.round) })
            #expect(rounds.isSubset(of: [.firstFour, .roundOf64]))
            #expect(rounds.contains(.roundOf64))
        }
    }

    @Test("After the championship the league is complete and the top team is champion")
    func final() async throws {
        try await withTestApp { app in
            let (auth, league) = try await activeLeague(app)
            try await advance(app, as: auth, .endOfTournament)
            let s = try await standings(app, league, as: auth)
            #expect(s.status == .complete)
            #expect(s.champions == s.rows.filter { $0.rank == 1 }.map(\.team.id))
            #expect(!s.champions.isEmpty)
            #expect(s.rows.allSatisfy { $0.projectedPointsRemaining == 0 })
            // Only the champion school's players can still be alive.
            #expect(s.rows.allSatisfy { $0.playersAlive <= 13 })
        }
    }

    @Test("The team page shows each player's points for that team, including dropped players")
    func contributions() async throws {
        try await withTestApp { app in
            let (auth, league) = try await activeLeague(app)
            try await advance(app, as: auth, .endOfRound)
            try await advance(app, as: auth, .endOfRound)
            let teamID = try #require(league.teams.first { $0.ownerUserID == auth.user.id }?.id)

            func team() async throws -> TeamDetailResponse {
                var result: TeamDetailResponse?
                try await app.testing().test(.GET, "leagues/\(league.id)/teams/\(teamID)", beforeRequest: { $0.authorize(auth) }) { res in
                    result = try res.content.decode(TeamDetailResponse.self)
                }
                return try #require(result)
            }
            let before = try await team()
            let row = try #require(try await standings(app, league, as: auth).rows.first { $0.team.id == teamID })
            #expect(before.contributions.reduce(0) { $0 + $1.starterPoints } == row.starterPoints)
            #expect(before.contributions.reduce(0) { $0 + $1.benchPoints } == row.benchPoints)

            // Drop a player who scored; his points stay with the team.
            let scorer = try #require(before.contributions.first { $0.starterPoints + $0.benchPoints != 0 })
            try await app.testing().test(.POST, "leagues/\(league.id)/teams/\(teamID)/drop", beforeRequest: { req in
                req.authorize(auth)
                try req.content.encode(DropPlayerRequest(playerID: scorer.player.id))
            }) { res in
                #expect(res.status == .ok)
            }
            let after = try await team()
            let dropped = try #require(after.contributions.first { $0.player.id == scorer.player.id })
            #expect(!dropped.isOnRoster)
            #expect(dropped.starterPoints == scorer.starterPoints)
        }
    }

    @Test("Only members can see standings")
    func membersOnly() async throws {
        try await withTestApp { app in
            let (_, league) = try await activeLeague(app)
            let outsider = try await app.signup("outsider")
            try await app.testing().test(.GET, "leagues/\(league.id)/standings", beforeRequest: { $0.authorize(outsider) }) { res in
                #expect(res.status == .notFound)
            }
        }
    }
}
