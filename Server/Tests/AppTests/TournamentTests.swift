import FantasyCore
import Fluent
import Testing
import VaporTesting
@testable import App

@Suite("Tournament and simulation")
struct TournamentTests {
    @Test("Before a tournament is loaded, /tournament is a 404 with no_tournament")
    func noTournament() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("viewer")
            try await app.testing().test(.GET, "tournament", beforeRequest: { $0.authorize(auth) }) { res in
                #expect(res.status == .notFound)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.code == APIErrorCode.noTournament)
            }
        }
    }

    @Test("Starting a simulation loads 68 teams, 884 players, and the opening games")
    func start() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("admin")
            let started = try await app.startSimulation(as: auth, seed: 7)
            let mock = MockTournament(seed: 7)

            #expect(started.seed == 7)
            #expect(started.teamCount == 68)
            #expect(started.playerCount == 68 * 13)
            #expect(started.currentRound == .firstFour)
            #expect(!started.isComplete)
            #expect(started.firstTipOff == mock.firstTipOff)
            #expect(try await GameRecord.query(on: app.db).count() == 32)

            try await app.testing().test(.GET, "tournament", beforeRequest: { $0.authorize(auth) }) { res in
                let decoded = try res.content.decode(TournamentResponse.self)
                #expect(decoded == started)
                // Rounds are readable names in the JSON.
                #expect(res.body.string.contains(#""currentRound":"firstFour""#))
            }
        }
    }

    @Test("Without a seed, the server picks a short random one")
    func randomSeed() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("admin")
            var started: TournamentResponse?
            try await app.testing().test(.POST, "admin/sim/start", beforeRequest: { req in
                req.authorize(auth)
                try req.content.encode(StartSimulationRequest())
            }) { res in
                #expect(res.status == .created)
                started = try res.content.decode(TournamentResponse.self)
            }
            let seed = try #require(started?.seed)
            #expect((1...TournamentController.maximumRandomSeed).contains(seed))
        }
    }

    @Test("Restarting replaces the tournament; the same seed gives the same players")
    func restart() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("admin")
            try await app.startSimulation(as: auth, seed: 7)
            let first = Set(try await PlayerRecord.query(on: app.db).all().map { try $0.requireID() })

            try await app.startSimulation(as: auth, seed: 7)
            let again = Set(try await PlayerRecord.query(on: app.db).all().map { try $0.requireID() })
            #expect(again == first)

            try await app.startSimulation(as: auth, seed: 8)
            let other = Set(try await PlayerRecord.query(on: app.db).all().map { try $0.requireID() })
            #expect(other.isDisjoint(with: first))
            #expect(try await PlayerRecord.query(on: app.db).count() == 884)
        }
    }

    @Test("The bracket starts with the First Four and the known Round of 64 games, without scores")
    func bracketBeforeGames() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("admin")
            try await app.startSimulation(as: auth)

            try await app.testing().test(.GET, "tournament/bracket", beforeRequest: { $0.authorize(auth) }) { res in
                #expect(res.status == .ok)
                let bracket = try res.content.decode(BracketResponse.self)
                #expect(bracket.rounds.map(\.round) == [.firstFour, .roundOf64])
                #expect(bracket.rounds.map(\.games.count) == [4, 28])
                let teams = bracket.rounds.flatMap(\.games).flatMap(\.teams)
                #expect(teams.allSatisfy { $0.score == nil })
                // First Four games pair two teams with the same seed.
                #expect(bracket.rounds[0].games.allSatisfy { Set($0.teams.map(\.school.seed)).count == 1 })
            }
        }
    }

    @Test("A finished game shows both scores, the winner, and the winner has more points")
    func bracketAfterGame() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("admin")
            try await app.startSimulation(as: auth)
            let played = try await app.playFirstGame()

            try await app.testing().test(.GET, "tournament/bracket", beforeRequest: { $0.authorize(auth) }) { res in
                let bracket = try res.content.decode(BracketResponse.self)
                let game = try #require(bracket.rounds.flatMap(\.games).first { $0.id == played.id })
                #expect(game.status == .final)
                #expect(game.winnerID == played.winnerID)
                let winner = try #require(game.teams.first { $0.school.id == played.winnerID })
                let loser = try #require(game.teams.first { $0.school.id != played.winnerID })
                #expect((winner.score ?? 0) > (loser.score ?? 0))
                #expect(loser.school.isEliminated)
            }
        }
    }

    @Test("Restarting is blocked while a league is drafting; setup leagues don't block it")
    func restartBlocked() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("admin")
            _ = try await app.createLeague(as: auth, name: "Still in setup")
            try await app.startSimulation(as: auth)
            try await app.startSimulation(as: auth, seed: 9)

            let drafting = try await app.createLeague(as: auth, name: "Drafting")
            try await setStatus(.drafting, league: drafting.id, on: app.db)

            try await app.testing().test(.POST, "admin/sim/start", beforeRequest: { req in
                req.authorize(auth)
                try req.content.encode(StartSimulationRequest(seed: 10))
            }) { res in
                #expect(res.status == .conflict)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.code == APIErrorCode.leaguesInProgress)
                #expect(error.reason == "A league has already started drafting. Loading a new tournament will send it back to setup.")
            }
            let state = try #require(try await TournamentStateRecord.query(on: app.db).first())
            #expect(state.seed == "9")
        }
    }

    @Test("A forced restart resets drafting leagues to setup and clears draft positions")
    func forcedRestart() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("admin")
            let league = try await app.createLeague(as: auth)
            try await app.startSimulation(as: auth)
            try await setStatus(.drafting, league: league.id, on: app.db)
            let team = try #require(try await LeagueTeam.query(on: app.db).first())
            team.draftPosition = 1
            try await team.save(on: app.db)

            try await app.startSimulation(as: auth, seed: 11, force: true)

            let reset = try #require(try await League.find(league.id, on: app.db))
            #expect(reset.status == .setup)
            let resetTeam = try #require(try await LeagueTeam.find(team.requireID(), on: app.db))
            #expect(resetTeam.draftPosition == nil)
        }
    }

    @Test("Admin routes don't exist outside simulation mode")
    func simulationModeOff() async throws {
        try await withApp(configure: { try await configure($0, simulationMode: false) }) { app in
            let auth = try await app.signup("admin")
            try await app.testing().test(.POST, "admin/sim/start", beforeRequest: { req in
                req.authorize(auth)
                try req.content.encode(StartSimulationRequest(seed: 1))
            }) { res in
                #expect(res.status == .notFound)
            }
        }
    }

    @Test("Tournament and admin routes require a login")
    func requiresLogin() async throws {
        try await withTestApp { app in
            for (method, path) in [(HTTPMethod.GET, "tournament"), (.GET, "tournament/bracket"), (.POST, "admin/sim/start")] {
                try await app.testing().test(method, path) { res in
                    #expect(res.status == .unauthorized)
                }
            }
        }
    }
}
