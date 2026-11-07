import FantasyCore
import Fluent
import Testing
import Vapor
import VaporTesting
@testable import App

@Suite("Live roster, waiver, game, and standings updates")
struct LiveLeagueTests {
    let rosters = RosterRouteTests()
    let gameLoop = GameLoopTests()

    /// Subscribes and returns the channel's sequence at that moment.
    func subscribe(_ client: LiveClient, to channel: LiveChannel) async throws -> Int {
        try await client.subscribe(channel)
        let messages = try await client.wait { messages in messages.contains { $0.event == .subscribed(channel) } }
        return try #require(messages.first { $0.event == .subscribed(channel) }?.sequence)
    }

    /// Updates on `channel` numbered one by one from just after `start`.
    func expectConsecutive(_ updates: [LiveMessage], after start: Int) {
        #expect(updates.compactMap(\.sequence) == Array((start + 1)..<(start + 1 + updates.count)))
    }

    // MARK: Rosters

    @Test("Lineup changes, drops, and adds push rosterChanged to other members")
    func rosterChanges() async throws {
        try await withLiveServer { app, port in
            let l = try await rosters.setUp(app)
            let channel = LiveChannel.league(l.league.id)
            let watcher = try await LiveClient.connect(port: port, token: l.second.token, on: app)
            let start = try await subscribe(watcher, to: channel)

            let base = "leagues/\(l.league.id)/teams/\(l.commishTeam)"
            let detail = try await rosters.team(app, l, l.commishTeam, as: l.commish)
            let dropped = try #require(detail.players.last)
            let fa = try await rosters.freeAgent(app, l)
            #expect(try await rosters.send(app, .PUT, "\(base)/lineup", as: l.commish, body: rosters.lineup(detail)).0 == .ok)
            #expect(try await rosters.send(app, .POST, "\(base)/drop", as: l.commish, body: DropPlayerRequest(playerID: dropped.player.id)).0 == .ok)
            #expect(try await rosters.send(app, .POST, "\(base)/add", as: l.commish, body: AddPlayerRequest(playerID: fa.id)).0 == .ok)

            let updates = try await watcher.wait { _ in watcher.updates(on: channel).count >= 3 }
                .filter { $0.channel == channel && $0.sequence != nil && $0.event.type != "subscribed" }
            #expect(updates.map(\.event) == Array(repeating: .rosterChanged(teamID: l.commishTeam), count: 3))
            expectConsecutive(updates, after: start)

            // Rejected changes push nothing.
            #expect(try await rosters.send(app, .POST, "\(base)/drop", as: l.commish, body: DropPlayerRequest(playerID: dropped.player.id)).0 == .notFound)
            try await Task.sleep(for: .milliseconds(200))
            #expect(watcher.updates(on: channel).count == 3)
            try await watcher.close()
        }
    }

    // MARK: The game loop

    @Test("Playing a round pushes games to the tournament channel, and standings, waivers, and the unlock to the league")
    func round() async throws {
        try await withLiveServer { app, port in
            let (commish, league) = try await gameLoop.activeLeague(app)
            let channel = LiveChannel.league(league.id)
            let leagueClient = try await LiveClient.connect(port: port, token: commish.token, on: app)
            let leagueStart = try await subscribe(leagueClient, to: channel)
            let tournamentClient = try await LiveClient.connect(port: port, token: commish.token, on: app)
            let tournamentStart = try await subscribe(tournamentClient, to: .tournament)

            try await gameLoop.advance(app, as: commish, .endOfRound)  // First Four

            // League: a standings update per final, then the unlock steps in
            // RULES.md §10 order, ending with lineupsUnlocked.
            let leagueUpdates = try await leagueClient.wait { _ in
                leagueClient.updates(on: channel).last?.event == .lineupsUnlocked(.firstFour)
            }.filter { $0.channel == channel && $0.sequence != nil && $0.event.type != "subscribed" }
            expectConsecutive(leagueUpdates, after: leagueStart)
            let types = leagueUpdates.map(\.event.type)
            #expect(types.prefix(4) == ["standingsChanged", "standingsChanged", "standingsChanged", "standingsChanged"])
            #expect(types.count(where: { $0 == "waiversProcessed" }) == 1)
            #expect(Set(types.dropFirst(4)).isSubset(of: ["rosterChanged", "waiversProcessed", "lineupsUnlocked"]))

            let claims = try await WaiverClaimRecord.query(on: app.db).all()
            guard case .waiversProcessed(let awarded, let failed) = leagueUpdates.first(where: { $0.event.type == "waiversProcessed" })?.event else {
                Issue.record("Expected waiversProcessed")
                return
            }
            #expect(awarded == claims.count(where: { $0.status == .awarded }))
            #expect(failed == claims.count(where: { $0.status == .failed }))

            // Tournament: each game tips off before it ends; each final names
            // the eliminated school.
            let games = try await GameRecord.query(on: app.db).filter(\.$round == .firstFour).all().compactMap(\.id)
            let tournamentUpdates = try await tournamentClient.wait { _ in
                tournamentClient.updates(on: .tournament).count(where: { $0.event.type == "teamEliminated" }) == 4
            }.filter { $0.channel == .tournament && $0.sequence != nil && $0.event.type != "subscribed" }
            expectConsecutive(tournamentUpdates, after: tournamentStart)
            for gameID in games {
                let started = tournamentUpdates.firstIndex { if case .gameStarted(gameID, .firstFour, _) = $0.event { true } else { false } }
                let final = tournamentUpdates.firstIndex { if case .gameFinal(let game) = $0.event { game.id == gameID } else { false } }
                #expect(started != nil && final != nil && started! < final!)
                guard let final, case .gameFinal(let game) = tournamentUpdates[final].event,
                      case .teamEliminated(let school) = tournamentUpdates[final + 1].event
                else {
                    Issue.record("Expected gameFinal then teamEliminated for \(gameID)")
                    continue
                }
                #expect(game.status == .final)
                #expect(game.teams.allSatisfy { $0.score != nil })
                #expect(game.teams.first { $0.school.id != game.winnerID }?.school == school)
                #expect(school.isEliminated)
            }

            // Each connection hears only its own channel.
            #expect(leagueClient.messages.allSatisfy { $0.channel == channel })
            #expect(tournamentClient.messages.allSatisfy { $0.channel == .tournament })
            try await leagueClient.close()
            try await tournamentClient.close()
        }
    }

    @Test("A stat correction pushes statCorrected and the affected league's standings; a forced restart pushes leagueReset")
    func correctionAndReset() async throws {
        try await withLiveServer { app, port in
            let (commish, league) = try await gameLoop.activeLeague(app) { $0.countsFirstFour = true }
            try await gameLoop.advance(app, as: commish, .endOfRound)
            let channel = LiveChannel.league(league.id)
            let client = try await LiveClient.connect(port: port, token: commish.token, on: app)
            let leagueStart = try await subscribe(client, to: channel)
            _ = try await subscribe(client, to: .tournament)

            // A player who was in a lineup for the game.
            var line: PlayerGameStatsRecord?
            for snapshot in try await LineupSnapshotRecord.query(on: app.db).all() where line == nil {
                line = try await PlayerGameStatsRecord.query(on: app.db)
                    .filter(\.$playerID == snapshot.playerID).filter(\.$gameID == snapshot.gameID).first()
            }
            let corrected = try #require(line)
            try await app.testing().test(.POST, "admin/sim/stat-correction", beforeRequest: { req in
                req.authorize(commish)
                try req.content.encode(StatCorrectionRequest(playerID: corrected.playerID, gameID: corrected.gameID, stats: corrected.stats))
            }) { res in
                #expect(res.status == .noContent)
            }
            try await client.wait { _ in client.updates(on: channel).count == 1 }
            #expect(client.updates(on: .tournament).map(\.event) == [.statCorrected(playerID: corrected.playerID, gameID: corrected.gameID)])
            #expect(client.updates(on: channel).map(\.event) == [.standingsChanged])

            try await app.startSimulation(as: commish, seed: 8, force: true)
            let updates = try await client.wait { _ in client.updates(on: channel).count == 2 }
                .filter { $0.channel == channel && $0.sequence != nil && $0.event.type != "subscribed" }
            #expect(updates.last?.event == .leagueReset)
            expectConsecutive(updates, after: leagueStart)
            try await client.close()
        }
    }
}
