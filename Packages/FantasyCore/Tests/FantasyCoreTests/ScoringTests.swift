import Foundation
import Testing
@testable import FantasyCore

@Suite("Scoring (RULES.md §5)")
struct ScoringTests {
    /// A 1x multiplier keeps the formula easy to read: points × seed.
    let settings: LeagueSettings = {
        var settings = LeagueSettings.defaults(teamCount: 8)
        settings.seedMultiplier.value = 1
        return settings
    }()

    // MARK: Raw points and the seed multiplier

    @Test("The default 0.25 setting makes a 16 seed count ×4.75, an 8 seed ×2.75, and a 1 seed ×1")
    func defaultMultiplier() {
        let defaults = LeagueSettings.defaults(teamCount: 8)
        #expect(defaults.points(for: StatLine(points: 10), seed: 16) == Decimal(string: "47.5")!)
        #expect(defaults.points(for: StatLine(points: 4), seed: 8) == 11)
        #expect(defaults.points(for: StatLine(points: 20), seed: 1) == 20)
    }

    @Test("A 1 seed always scores raw points, at every setting", arguments: SeedMultiplier.allowedValues)
    func oneSeedIsRaw(value: Decimal) {
        var custom = settings
        custom.seedMultiplier.value = value
        #expect(custom.points(for: StatLine(points: 17, turnovers: 2), seed: 1) == 15)
    }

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

    @Test("A 0.5 setting makes a 16 seed count ×8.5")
    func halfMultiplier() {
        var half = settings
        half.seedMultiplier.value = Decimal(string: "0.5")!
        #expect(half.points(for: StatLine(points: 10), seed: 16) == 85)
    }

    @Test("A 2 setting makes a 16 seed count ×31")
    func doubleMultiplier() {
        var double = settings
        double.seedMultiplier.value = 2
        #expect(double.points(for: StatLine(points: 10), seed: 16) == 310)
    }

    @Test("Lower settings shrink the gap between seeds")
    func lowerSettingShrinksGap() {
        var quarter = settings
        quarter.seedMultiplier.value = Decimal(string: "0.25")!
        let line = StatLine(points: 10)
        let gapAtOne = settings.points(for: line, seed: 16) / settings.points(for: line, seed: 1)
        let gapAtQuarter = quarter.points(for: line, seed: 16) / quarter.points(for: line, seed: 1)
        #expect(gapAtOne == 16)
        #expect(gapAtQuarter == Decimal(string: "4.75")!)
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

    @Test("Projected points use season averages × the seed multiplier")
    func projectedPoints() {
        let averages = SeasonAverages(
            points: Decimal(string: "15.5")!,
            rebounds: Decimal(string: "6.2")!,
            assists: Decimal(string: "3.1")!,
            steals: 1,
            blocks: Decimal(string: "0.5")!,
            turnovers: Decimal(string: "2.3")!
        )
        // Raw: 15.5 + 6.2 + 3.1 + 1 + 0.5 - 2.3 = 24.0, × (1 + 3 × 1) for a 4 seed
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
        var withFirstFour = settings
        withFirstFour.countsFirstFour = true
        #expect(withFirstFour.teamScores(data)[f.teamID]?.starterPoints == 160)

        // Off by default (RULES.md §9).
        #expect(settings.teamScores(data)[f.teamID] == nil)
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
