import FantasyCore
import Fluent
import Testing
import VaporTesting
@testable import App

@Suite("Game loop and simulation controls")
struct GameLoopTests {
    /// A commissioner and three CPU teams, drafted and active, with a loaded tournament.
    func activeLeague(
        _ app: Application,
        configure: (inout LeagueSettings) -> Void = { _ in }
    ) async throws -> (AuthResponse, LeagueResponse) {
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

    @discardableResult
    func advance(_ app: Application, as auth: AuthResponse, _ mode: AdvanceSimulationRequest.Mode, hours: Double? = nil) async throws -> SimulationStatusResponse {
        var result: SimulationStatusResponse?
        try await app.testing().test(.POST, "admin/sim/advance", beforeRequest: { req in
            req.authorize(auth)
            try req.content.encode(AdvanceSimulationRequest(mode: mode, hours: hours))
        }) { res in
            #expect(res.status == .ok, "\(res.body.string)")
            result = try res.content.decode(SimulationStatusResponse.self)
        }
        return try #require(result)
    }

    func status(_ app: Application, as auth: AuthResponse) async throws -> SimulationStatusResponse {
        var result: SimulationStatusResponse?
        try await app.testing().test(.GET, "admin/sim", beforeRequest: { $0.authorize(auth) }) { res in
            result = try res.content.decode(SimulationStatusResponse.self)
        }
        return try #require(result)
    }

    // MARK: Starting and stepping

    @Test("A new simulation starts paused, an hour before the first tip-off")
    func startsPaused() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("admin")
            try await app.startSimulation(as: auth)
            let mock = MockTournament(seed: 7)
            let firstTip = try #require(mock.firstTipOff)

            let s = try await status(app, as: auth)
            #expect(s.speed == 0)
            #expect(s.eventsPlayed == 0)
            #expect(s.simulatedTime == firstTip.addingTimeInterval(-3600))
            #expect(s.nextEventAt == firstTip)
            #expect(s.currentRound == .firstFour)

            // Ticking while paused does nothing.
            try await app.simulation.tick(rosters: app.rosters, on: app.db, logger: app.logger)
            #expect(try await status(app, as: auth).eventsPlayed == 0)
        }
    }

    @Test("Advancing one event tips off the first game and moves the clock to it")
    func nextEvent() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("admin")
            try await app.startSimulation(as: auth)
            let first = try #require(MockTournament(seed: 7).games.min { $0.tipOff < $1.tipOff })

            let s = try await advance(app, as: auth, .nextEvent)
            #expect(s.eventsPlayed >= 1)
            #expect(s.simulatedTime == first.tipOff)
            let game = try #require(try await GameRecord.find(first.id, on: app.db))
            #expect(game.status == .inProgress)
        }
    }

    @Test("Advancing by hours plays only what happens in that time; bad hours are rejected")
    func hours() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("admin")
            try await app.startSimulation(as: auth)
            #expect(try await advance(app, as: auth, .hours, hours: 0.5).eventsPlayed == 0)
            #expect(try await advance(app, as: auth, .hours, hours: 1).eventsPlayed > 0)

            try await app.testing().test(.POST, "admin/sim/advance", beforeRequest: { req in
                req.authorize(auth)
                try req.content.encode(AdvanceSimulationRequest(mode: .hours))
            }) { res in
                #expect(res.status == .badRequest)
            }
        }
    }

    // MARK: A league through the tournament

    @Test("End of the First Four: games final, losers out, the next round created, and the league's unlock processed")
    func endOfFirstFour() async throws {
        try await withTestApp { app in
            let (auth, league) = try await activeLeague(app)
            let s = try await advance(app, as: auth, .endOfRound)
            #expect(s.currentRound == .roundOf64)

            let firstFour = try await GameRecord.query(on: app.db).filter(\.$round == .firstFour).all()
            #expect(firstFour.count == 4)
            #expect(firstFour.allSatisfy { $0.status == .final })
            #expect(try await NCAATeamRecord.query(on: app.db).filter(\.$isEliminated == true).count() == 4)
            #expect(try await GameRecord.query(on: app.db).filter(\.$round == .roundOf64).count() == 32)

            let unlocks = try await RoundUnlockRecord.query(on: app.db).all()
            #expect(unlocks.map(\.round) == [.firstFour])
            #expect(try await League.find(league.id, on: app.db)?.lastWaiverRunAt != nil)
        }
    }

    @Test("Round of 64: snapshots at tip-off, CPU teams drop eliminated players, and waiver order follows the scores")
    func roundOf64() async throws {
        try await withTestApp { app in
            let (auth, league) = try await activeLeague(app)
            try await advance(app, as: auth, .endOfRound)  // First Four
            try await advance(app, as: auth, .endOfRound)  // Round of 64

            let r64 = Set(try await GameRecord.query(on: app.db).filter(\.$round == .roundOf64).all().compactMap(\.id))
            let snapshots = try await LineupSnapshotRecord.query(on: app.db).all()
            #expect(snapshots.contains { r64.contains($0.gameID) })
            let keys = snapshots.map { "\($0.playerID)-\($0.gameID)" }
            #expect(Set(keys).count == keys.count)

            // CPU teams kept no eliminated players through the unlock.
            let eliminated = Set(try await NCAATeamRecord.query(on: app.db).filter(\.$isEliminated == true).all().compactMap(\.id))
            let schoolOf = Dictionary(uniqueKeysWithValues: try await PlayerRecord.query(on: app.db).all().map { (try $0.requireID(), $0.$ncaaTeam.id) })
            let leagueRecord = try await LeagueController.loadLeague(league.id, on: app.db)
            let cpuTeams = Set(leagueRecord.teams.filter { $0.$owner.id == nil }.compactMap(\.id))
            let cpuEntries = try await RosterEntryRecord.query(on: app.db).filter(\.$team.$id ~~ Array(cpuTeams)).all()
            #expect(cpuEntries.allSatisfy { !eliminated.contains(schoolOf[$0.playerID] ?? UUID()) })

            // Waiver order is reverse standings now that there are scores.
            let loaded = leagueRecord
            let data = try await TournamentData.load(on: app.db)
            let scores = try await LeagueScores.load(league: loaded, data: data, on: app.db)
            #expect(scores.values.contains { $0.starterPoints > 0 })
            let expected = Waivers.order(teams: try loaded.teams.map(DraftService.fantasyTeam), scores: scores, isFirstRun: false)
            try await app.testing().test(.GET, "leagues/\(league.id)/waivers", beforeRequest: { $0.authorize(auth) }) { res in
                let order = try res.content.decode(WaiversResponse.self).order.map(\.id)
                #expect(order == expected)
            }
        }
    }

    @Test("The whole tournament plays out, the league completes, and rosters freeze")
    func wholeTournament() async throws {
        try await withTestApp { app in
            let (auth, league) = try await activeLeague(app)
            let s = try await advance(app, as: auth, .endOfTournament)
            #expect(s.isComplete)
            #expect(s.nextEventAt == nil)
            #expect(try await GameRecord.query(on: app.db).count() == 67)
            #expect(try await GameRecord.query(on: app.db).filter(\.$status == .final).count() == 67)
            #expect(try await NCAATeamRecord.query(on: app.db).filter(\.$isEliminated == false).count() == 1)
            #expect(try await League.find(league.id, on: app.db)?.status == .complete)
            // One unlock per round except the championship.
            #expect(try await RoundUnlockRecord.query(on: app.db).count() == 6)

            let teamID = try #require(league.teams.first?.id)
            let fa = try #require(try await PlayerRecord.query(on: app.db).first()?.requireID())
            try await app.testing().test(.POST, "leagues/\(league.id)/teams/\(teamID)/add", beforeRequest: { req in
                req.authorize(auth)
                try req.content.encode(AddPlayerRequest(playerID: fa))
            }) { res in
                #expect(res.status == .conflict)
                #expect(res.body.string.contains("over"))
            }
        }
    }

    @Test("An unlock delay holds unlock processing until the delay passes")
    func unlockDelay() async throws {
        try await withTestApp { app in
            let (auth, _) = try await activeLeague(app) { $0.unlockDelayMinutes = 60 }
            // Play the First Four game by game, without waiting out the delay.
            while try await status(app, as: auth).currentRound == .firstFour {
                try await advance(app, as: auth, .nextEvent)
            }
            #expect(try await RoundUnlockRecord.query(on: app.db).count() == 0)
            let lastEnd = try #require(try await GameRecord.query(on: app.db).filter(\.$round == .firstFour).all().compactMap(\.endedAt).max())

            try await advance(app, as: auth, .hours, hours: 1)
            let unlock = try #require(try await RoundUnlockRecord.query(on: app.db).first())
            #expect(unlock.unlockedAt == lastEnd.addingTimeInterval(3600))
        }
    }

    @Test("Drafting leagues get snapshots for players already drafted (RULES.md §4)")
    func draftingLeagueSnapshots() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            var settings = LeagueSettings.defaults(teamCount: 4)
            settings.pickTimer = .off
            let league = try await app.createLeague(as: commish, settings: settings)
            try await app.testing().test(.POST, "leagues/\(league.id)/cpu-teams", beforeRequest: { $0.authorize(commish) })
            try await app.startSimulation(as: commish)
            try await app.testing().test(.POST, "leagues/\(league.id)/draft/start", beforeRequest: { $0.authorize(commish) })
            for _ in 0..<3 {
                try await app.testing().test(.POST, "leagues/\(league.id)/draft/force-autopick", beforeRequest: { $0.authorize(commish) })
            }
            #expect(try await League.find(league.id, on: app.db)?.status == .drafting)

            try await advance(app, as: commish, .endOfTournament)
            #expect(try await LineupSnapshotRecord.query(on: app.db).count() > 0)
        }
    }

    // MARK: Corrections and restarts

    @Test("A stat correction updates the box score and the fantasy points shown")
    func statCorrection() async throws {
        try await withTestApp { app in
            let (auth, league) = try await activeLeague(app) { $0.countsFirstFour = true }
            try await advance(app, as: auth, .endOfRound)
            let line = try #require(try await PlayerGameStatsRecord.query(on: app.db).first())
            var corrected = line.stats
            corrected.points += 100

            try await app.testing().test(.POST, "admin/sim/stat-correction", beforeRequest: { req in
                req.authorize(auth)
                try req.content.encode(StatCorrectionRequest(playerID: line.playerID, gameID: line.gameID, stats: corrected))
            }) { res in
                #expect(res.status == .noContent)
            }
            try await app.testing().test(.GET, "leagues/\(league.id)/players/\(line.playerID)", beforeRequest: { $0.authorize(auth) }) { res in
                let detail = try res.content.decode(PlayerDetailResponse.self)
                let entry = try #require(detail.gameLog.first { $0.gameID == line.gameID })
                #expect(entry.stats == corrected)
                #expect(entry.fantasyPoints == LeagueSettings.defaults(teamCount: 4).with { $0.countsFirstFour = true }
                    .points(for: corrected, seed: detail.player.school.seed))
            }

            try await app.testing().test(.POST, "admin/sim/stat-correction", beforeRequest: { req in
                req.authorize(auth)
                try req.content.encode(StatCorrectionRequest(playerID: UUID(), gameID: line.gameID, stats: corrected))
            }) { res in
                #expect(res.status == .notFound)
            }
        }
    }

    @Test("After a restart, the simulation rebuilds from its seed and event count and keeps going")
    func restore() async throws {
        try await withTestApp { app in
            let (auth, _) = try await activeLeague(app)
            let before = try await advance(app, as: auth, .endOfRound)

            // A fresh service, as after a server restart.
            let clock = SimulatedClock(start: Date(), speed: 0)
            let restored = SimulationService(clock: clock, events: app.events, gate: app.transactionGate)
            try await restored.restore(on: app.db, logger: app.logger)
            let rebuilt = try #require(await restored.tournament)

            let saved = Dictionary(uniqueKeysWithValues: try await GameRecord.query(on: app.db).all().map { (try $0.requireID(), try $0.model()) })
            #expect(rebuilt.games.count == saved.count)
            for game in rebuilt.games {
                #expect(saved[game.id]?.status == game.status)
                #expect(saved[game.id]?.winnerID == game.winnerID)
            }
            #expect(clock.now == before.simulatedTime)
            #expect(clock.speed == 0)

            // The restored service carries on from there.
            app.simulation = restored
            app.tournamentClock = clock
            let after = try await advance(app, as: auth, .endOfRound)
            #expect(after.currentRound == .roundOf32)
        }
    }

    @Test("Simulation controls need a loaded tournament")
    func needsTournament() async throws {
        try await withTestApp { app in
            let auth = try await app.signup("admin")
            try await app.testing().test(.GET, "admin/sim", beforeRequest: { $0.authorize(auth) }) { res in
                #expect(res.status == .notFound)
            }
        }
    }
}

private extension LeagueSettings {
    func with(_ change: (inout LeagueSettings) -> Void) -> LeagueSettings {
        var copy = self
        change(&copy)
        return copy
    }
}
