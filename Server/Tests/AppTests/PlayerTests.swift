import FantasyCore
import Fluent
import Testing
import VaporTesting
@testable import App

@Suite("League player lists")
struct PlayerTests {
    /// A commissioner with a league and a loaded tournament.
    func setUp(_ app: Application, settings: LeagueSettings? = nil) async throws -> (AuthResponse, LeagueResponse) {
        let auth = try await app.signup("commish")
        let league = try await app.createLeague(as: auth, settings: settings)
        try await app.startSimulation(as: auth)
        return (auth, league)
    }

    func list(_ app: Application, _ league: LeagueResponse, as auth: AuthResponse, query: String = "") async throws -> PlayerListResponse {
        var result: PlayerListResponse?
        try await app.testing().test(.GET, "leagues/\(league.id)/players\(query)", beforeRequest: { $0.authorize(auth) }) { res in
            #expect(res.status == .ok)
            result = try res.content.decode(PlayerListResponse.self)
        }
        return try #require(result)
    }

    @Test("The default list is the first 50 players, best projected tournament points first")
    func defaultList() async throws {
        try await withTestApp { app in
            let (auth, league) = try await setUp(app)
            let response = try await list(app, league, as: auth)

            #expect(response.total == 884)
            #expect(response.players.count == PlayerListResponse.defaultLimit)
            let points = response.players.map(\.projectedTournamentPoints)
            #expect(points == points.sorted(by: >))
        }
    }

    @Test("Projections match FantasyCore for the league's own settings")
    func projectionsMatchRules() async throws {
        try await withTestApp { app in
            var settings = LeagueSettings.defaults(teamCount: 10)
            settings.seedMultiplier.value = 2
            let (auth, league) = try await setUp(app, settings: settings)
            let mock = MockTournament(seed: 7)
            let expected = settings.projectedRemainingPoints(for: mock.players, pool: mock.pool, schedule: mock.schedule)

            let response = try await list(app, league, as: auth, query: "?limit=200")
            for player in response.players {
                #expect(player.projectedTournamentPoints == expected[player.id])
                #expect(player.projectedPointsPerGame == settings.projectedPoints(for: player.seasonAverages, seed: player.school.seed))
            }
        }
    }

    @Test("Two leagues with different settings see different projections for the same player")
    func projectionsPerLeague() async throws {
        try await withTestApp { app in
            let (auth, standard) = try await setUp(app)
            var noSeeds = LeagueSettings.defaults(teamCount: 10)
            noSeeds.seedMultiplier.isEnabled = false
            let other = try await app.createLeague(as: auth, name: "No seeds", settings: noSeeds)

            let a = try await list(app, standard, as: auth, query: "?limit=200")
            let lowSeed = try #require(a.players.first { $0.school.seed == 16 })
            // Without the seed bonus, 16 seeds rank far lower, so look the
            // player up by school rather than in league B's top 200.
            let b = try await list(app, other, as: auth, query: "?school=\(lowSeed.school.id)")
            let sameInB = try #require(b.players.first { $0.id == lowSeed.id })
            #expect(lowSeed.projectedPointsPerGame > sameInB.projectedPointsPerGame)
        }
    }

    @Test("Limit and offset page through the same order; limit is capped at 200")
    func paging() async throws {
        try await withTestApp { app in
            let (auth, league) = try await setUp(app)
            let all = try await list(app, league, as: auth, query: "?limit=200")
            let page = try await list(app, league, as: auth, query: "?limit=10&offset=20")
            #expect(page.players.map(\.id) == Array(all.players[20..<30]).map(\.id))

            let capped = try await list(app, league, as: auth, query: "?limit=5000")
            #expect(capped.players.count == PlayerListResponse.maximumLimit)
        }
    }

    @Test("Position filters use lineup eligibility: G includes PG and SG")
    func positionFilter() async throws {
        try await withTestApp { app in
            let (auth, league) = try await setUp(app)
            let guards = try await list(app, league, as: auth, query: "?position=G&limit=200")
            #expect(Set(guards.players.map(\.position)) == [.pointGuard, .shootingGuard])
            #expect(guards.total == 68 * 5)

            let centers = try await list(app, league, as: auth, query: "?position=C&limit=200")
            #expect(Set(centers.players.map(\.position)) == [.center])
            #expect(centers.total == 68 * 2)
        }
    }

    @Test("School, search, and eliminated filters")
    func otherFilters() async throws {
        try await withTestApp { app in
            let (auth, league) = try await setUp(app)
            let mock = MockTournament(seed: 7)
            let school = try #require(mock.ncaaTeams.first { $0.region == "East" && $0.seed == 1 })

            let bySchool = try await list(app, league, as: auth, query: "?school=\(school.id)")
            #expect(bySchool.total == 13)
            #expect(bySchool.players.allSatisfy { $0.school.id == school.id })

            let wanted = try #require(mock.players.filter { $0.ncaaTeamID == school.id }.dropFirst(2).first)
            let search = try #require(wanted.name.lowercased().addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed))
            let bySearch = try await list(app, league, as: auth, query: "?search=\(search)")
            #expect(bySearch.players.map(\.name) == [wanted.name])

            let played = try await app.playFirstGame()
            let loser = played.winnerID == played.firstTeamID ? played.secondTeamID : played.firstTeamID
            let eliminated = try await list(app, league, as: auth, query: "?eliminated=true")
            #expect(eliminated.total == 13)
            #expect(eliminated.players.allSatisfy { $0.school.id == loser && $0.projectedTournamentPoints == 0 })
            let alive = try await list(app, league, as: auth, query: "?eliminated=false")
            #expect(alive.total == 884 - 13)
        }
    }

    @Test("Player detail shows the game log with fantasy points under the league's settings")
    func detail() async throws {
        try await withTestApp { app in
            var settings = LeagueSettings.defaults(teamCount: 10)
            settings.countsFirstFour = true
            let (auth, league) = try await setUp(app, settings: settings)
            let played = try await app.playFirstGame()
            let mock = MockTournament(seed: 7)
            let player = try #require(mock.players.first { $0.ncaaTeamID == played.firstTeamID })
            let seed = try #require(mock.ncaaTeams.first { $0.id == played.firstTeamID }?.seed)

            try await app.testing().test(.GET, "leagues/\(league.id)/players/\(player.id)", beforeRequest: { $0.authorize(auth) }) { res in
                #expect(res.status == .ok)
                let detail = try res.content.decode(PlayerDetailResponse.self)
                #expect(detail.player.id == player.id)
                let entry = try #require(detail.gameLog.first)
                #expect(entry.gameID == played.id)
                #expect(entry.opponent.id == played.secondTeamID)
                let stats = try #require(entry.stats)
                #expect(entry.fantasyPoints == settings.points(for: stats, seed: seed))
            }
        }
    }

    @Test("With First Four scoring off, a First Four box score shows but earns no points")
    func firstFourNotCounted() async throws {
        try await withTestApp { app in
            let (auth, league) = try await setUp(app)
            let played = try await app.playFirstGame()
            let player = try #require(MockTournament(seed: 7).players.first { $0.ncaaTeamID == played.firstTeamID })

            try await app.testing().test(.GET, "leagues/\(league.id)/players/\(player.id)", beforeRequest: { $0.authorize(auth) }) { res in
                let detail = try res.content.decode(PlayerDetailResponse.self)
                let entry = try #require(detail.gameLog.first)
                #expect(entry.stats != nil)
                #expect(entry.fantasyPoints == nil)
            }
        }
    }

    @Test("Non-members, unknown players, and a missing tournament are 404s")
    func notFound() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let outsider = try await app.signup("outsider")
            let league = try await app.createLeague(as: commish)

            try await app.testing().test(.GET, "leagues/\(league.id)/players", beforeRequest: { $0.authorize(commish) }) { res in
                #expect(res.status == .notFound)
                let decoded = try res.content.decode(APIErrorResponse.self)
                #expect(decoded.code == APIErrorCode.noTournament)
            }

            try await app.startSimulation(as: commish)
            try await app.testing().test(.GET, "leagues/\(league.id)/players", beforeRequest: { $0.authorize(outsider) }) { res in
                #expect(res.status == .notFound)
            }
            try await app.testing().test(.GET, "leagues/\(league.id)/players/\(UUID())", beforeRequest: { $0.authorize(commish) }) { res in
                #expect(res.status == .notFound)
            }
        }
    }
}
