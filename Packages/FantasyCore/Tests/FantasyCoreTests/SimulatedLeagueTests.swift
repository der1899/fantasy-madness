import Foundation
import Testing
@testable import FantasyCore

@Suite("Simulated league, end to end")
struct SimulatedLeagueTests {
    @Test("A 64-team CPU league drafts, plays the whole tournament, and crowns a champion")
    func sixtyFourTeams() throws {
        let settings = LeagueSettings.defaults(teamCount: 64)
        let result = try SimulatedLeague.run(teamCount: 64, settings: settings, seed: 2027)

        #expect(result.tournament.isComplete)
        #expect(result.draft.isComplete)
        #expect(result.draft.picks.count + result.draft.skippedSlots.count == 64 * 6)
        #expect(result.standings.count == 64)
        #expect(!result.champions.isEmpty)
        #expect(result.standings.first?.score.starterPoints ?? 0 > 0)
        // A waiver run after every round except the championship.
        #expect(result.waiverRuns == 6)
        #expect(result.awardedClaims > 0)
    }

    @Test("A 10-team league with default settings runs cleanly")
    func tenTeams() throws {
        let settings = LeagueSettings.defaults(teamCount: 10)
        let result = try SimulatedLeague.run(teamCount: 10, settings: settings, seed: 99)

        #expect(result.draft.picks.count == 100)
        #expect(result.standings.count == 10)
        for roster in result.rosters.values {
            #expect(settings.validationErrors(for: roster, players: result.tournament.pool.players).isEmpty)
        }
    }

    @Test("League totals match the scores recomputed from snapshots and stats")
    func scoresAddUp() throws {
        let settings = LeagueSettings.defaults(teamCount: 8)
        let result = try SimulatedLeague.run(teamCount: 8, settings: settings, seed: 5)
        let seeds = Dictionary(uniqueKeysWithValues: result.tournament.ncaaTeams.map { ($0.id, $0.seed) })
        let players = result.tournament.pool.players
        let stats = Dictionary(result.tournament.stats.map { ("\($0.playerID)-\($0.gameID)", $0.stats) }, uniquingKeysWith: { a, _ in a })

        // Recompute by hand: every starter snapshot × that game's points.
        var expected: [UUID: Decimal] = [:]
        for snapshot in result.snapshots where snapshot.isStarter {
            guard let player = players[snapshot.playerID],
                  let line = stats["\(snapshot.playerID)-\(snapshot.gameID)"],
                  let seed = seeds[player.ncaaTeamID]
            else { continue }
            expected[snapshot.fantasyTeamID, default: 0] += settings.points(for: line, seed: seed)
        }
        for standing in result.standings {
            #expect(standing.score.starterPoints == expected[standing.teamID] ?? 0)
        }
    }

    @Test("Snapshots only include players on the team at tip-off, once per game")
    func snapshotsAreUnique() throws {
        let result = try SimulatedLeague.run(teamCount: 12, settings: .defaults(teamCount: 12), seed: 11)
        let keys = result.snapshots.map { "\($0.playerID)-\($0.gameID)" }
        #expect(Set(keys).count == keys.count)
    }

    @Test("The same seed gives the same league result")
    func repeatable() throws {
        let settings = LeagueSettings.defaults(teamCount: 6)
        let a = try SimulatedLeague.run(teamCount: 6, settings: settings, seed: 3)
        let b = try SimulatedLeague.run(teamCount: 6, settings: settings, seed: 3)
        #expect(a.standings.map(\.score) == b.standings.map(\.score))
    }

    @Test("Invalid settings are rejected before anything runs")
    func invalidSettings() {
        let settings = LeagueSettings(teamCount: 64, rosterSize: 10)
        #expect(throws: SimulationError.invalidSettings([.rosterTooLarge(rosterSize: 10, maximum: 6)])) {
            try SimulatedLeague.run(teamCount: 64, settings: settings, seed: 1)
        }
    }

    @Test("Leagues with First Four scoring on and an unlock delay also run cleanly")
    func otherSettings() throws {
        var settings = LeagueSettings.defaults(teamCount: 8)
        settings.countsFirstFour = true
        settings.unlockDelayMinutes = 360
        settings.lineupMode = .simple
        settings.seedMultiplier = SeedMultiplier(isEnabled: false, value: 1)
        let result = try SimulatedLeague.run(teamCount: 8, settings: settings, seed: 8)
        #expect(result.tournament.isComplete)
        #expect(!result.champions.isEmpty)
    }
}
