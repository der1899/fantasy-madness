import Foundation
import Testing
@testable import FantasyCore

@Suite("Scoring (RULES.md §5)")
struct ScoringTests {
    let settings = LeagueSettings.defaults(teamCount: 8)

    // MARK: Raw points and the seed multiplier

    @Test("Raw points use the default stat values")
    func rawPointsDefaults() {
        let line = StatLine(points: 20, rebounds: 5, assists: 3, steals: 2, blocks: 1, turnovers: 4)
        #expect(settings.rawPoints(for: line) == 27)
    }

    @Test("Raw points use custom stat values")
    func rawPointsCustom() {
        var custom = settings
        custom.statValues = StatValues(point: 1, rebound: Decimal(string: "1.5")!, assist: 2, steal: 3, block: 3, turnover: -2)
        let line = StatLine(points: 10, rebounds: 4, assists: 2, steals: 1, blocks: 1, turnovers: 1)
        // 10 + 6 + 4 + 3 + 3 - 2
        #expect(custom.rawPoints(for: line) == 24)
    }

    @Test("RULES.md example: 16 seed with 10 raw points earns 160; 1 seed with 30 earns 30")
    func rulesExample() {
        #expect(settings.points(for: StatLine(points: 10), seed: 16) == 160)
        #expect(settings.points(for: StatLine(points: 30), seed: 1) == 30)
    }

    @Test("A 0.5 setting makes a 16 seed count ×8")
    func halfMultiplier() {
        var half = settings
        half.seedMultiplier.value = Decimal(string: "0.5")!
        #expect(half.points(for: StatLine(points: 10), seed: 16) == 80)
    }

    @Test("A 0.25 setting gives fractional points for low seeds")
    func quarterMultiplier() {
        var quarter = settings
        quarter.seedMultiplier.value = Decimal(string: "0.25")!
        #expect(quarter.points(for: StatLine(points: 10), seed: 3) == Decimal(string: "7.5")!)
    }

    @Test("The multiplier applies to negative stats")
    func negativeStatsMultiplied() {
        #expect(settings.points(for: StatLine(turnovers: 1), seed: 16) == -16)
    }

    @Test("A disabled multiplier gives raw points for every seed", arguments: [1, 8, 16])
    func disabledMultiplier(seed: Int) {
        var disabled = settings
        disabled.seedMultiplier.isEnabled = false
        #expect(disabled.points(for: StatLine(points: 10, turnovers: 2), seed: seed) == 8)
    }

    @Test("Projected points use season averages × seed × setting")
    func projectedPoints() {
        let averages = SeasonAverages(
            points: Decimal(string: "15.5")!,
            rebounds: Decimal(string: "6.2")!,
            assists: Decimal(string: "3.1")!,
            steals: 1,
            blocks: Decimal(string: "0.5")!,
            turnovers: Decimal(string: "2.3")!
        )
        // Raw: 15.5 + 6.2 + 3.1 + 1 + 0.5 - 2.3 = 24.0, × seed 4
        #expect(settings.projectedPoints(for: averages, seed: 4) == 96)
    }

    // MARK: Team scores

    /// A small tournament: one 1-seed player and one 16-seed player.
    struct Fixture {
        let topSeed = NCAATeam(name: "Top", seed: 1, region: "East")
        let lowSeed = NCAATeam(name: "Low", seed: 16, region: "East")
        let star: Player
        let underdog: Player
        let roundOf64: Game
        let firstFour: Game
        let teamID = UUID()

        init() {
            star = Player(name: "Star", ncaaTeamID: topSeed.id, position: .guard)
            underdog = Player(name: "Underdog", ncaaTeamID: lowSeed.id, position: .forward)
            roundOf64 = Game(round: .roundOf64, firstTeamID: topSeed.id, secondTeamID: lowSeed.id, tipOff: .now)
            firstFour = Game(round: .firstFour, firstTeamID: lowSeed.id, secondTeamID: UUID(), tipOff: .now)
        }

        func data(stats: [PlayerGameStats], snapshots: [LineupSnapshot]) -> ScoringData {
            ScoringData(
                ncaaTeams: [topSeed, lowSeed],
                players: [star, underdog],
                games: [roundOf64, firstFour],
                stats: stats,
                snapshots: snapshots
            )
        }
    }

    @Test("Starter and bench points are tracked separately")
    func startersAndBench() {
        let f = Fixture()
        let data = f.data(
            stats: [
                PlayerGameStats(playerID: f.star.id, gameID: f.roundOf64.id, stats: StatLine(points: 30)),
                PlayerGameStats(playerID: f.underdog.id, gameID: f.roundOf64.id, stats: StatLine(points: 10)),
            ],
            snapshots: [
                LineupSnapshot(fantasyTeamID: f.teamID, playerID: f.star.id, gameID: f.roundOf64.id, isStarter: true),
                LineupSnapshot(fantasyTeamID: f.teamID, playerID: f.underdog.id, gameID: f.roundOf64.id, isStarter: false),
            ]
        )
        #expect(settings.teamScores(data)[f.teamID] == TeamScore(starterPoints: 30, benchPoints: 160))
    }

    @Test("First Four games count only when the league setting is on")
    func firstFourSetting() {
        let f = Fixture()
        let data = f.data(
            stats: [PlayerGameStats(playerID: f.underdog.id, gameID: f.firstFour.id, stats: StatLine(points: 10))],
            snapshots: [LineupSnapshot(fantasyTeamID: f.teamID, playerID: f.underdog.id, gameID: f.firstFour.id, isStarter: true)]
        )
        #expect(settings.teamScores(data)[f.teamID]?.starterPoints == 160)

        var noFirstFour = settings
        noFirstFour.countsFirstFour = false
        #expect(noFirstFour.teamScores(data)[f.teamID] == nil)
    }

    @Test("A stat correction changes the score on the next calculation")
    func statCorrection() {
        let f = Fixture()
        let snapshot = LineupSnapshot(fantasyTeamID: f.teamID, playerID: f.star.id, gameID: f.roundOf64.id, isStarter: true)
        var stats = PlayerGameStats(playerID: f.star.id, gameID: f.roundOf64.id, stats: StatLine(points: 30))

        #expect(settings.teamScores(f.data(stats: [stats], snapshots: [snapshot]))[f.teamID]?.starterPoints == 30)
        stats.stats.rebounds = 5
        #expect(settings.teamScores(f.data(stats: [stats], snapshots: [snapshot]))[f.teamID]?.starterPoints == 35)
    }

    @Test("A player without a snapshot scores nothing for a fantasy team")
    func noSnapshotNoPoints() {
        let f = Fixture()
        let data = f.data(
            stats: [PlayerGameStats(playerID: f.star.id, gameID: f.roundOf64.id, stats: StatLine(points: 30))],
            snapshots: []
        )
        #expect(settings.teamScores(data).isEmpty)
    }

    @Test("A snapshot with no stats (did not play) scores nothing")
    func snapshotWithoutStats() {
        let f = Fixture()
        let data = f.data(
            stats: [],
            snapshots: [LineupSnapshot(fantasyTeamID: f.teamID, playerID: f.star.id, gameID: f.roundOf64.id, isStarter: true)]
        )
        #expect(settings.teamScores(data)[f.teamID] == nil)
    }
}
