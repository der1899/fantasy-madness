import Foundation
import Testing
@testable import FantasyCore

@Suite("Projected points for the rest of the tournament (RULES.md §5.3)")
struct ProjectionTests {
    let settings = LeagueSettings.defaults(teamCount: 8)
    let start = Date(timeIntervalSince1970: 0)

    // MARK: Survival table

    @Test("Every seed's chance of playing never rises in later rounds", arguments: 1...16)
    func oddsNeverRise(seed: Int) throws {
        let odds = try #require(SeedSurvival.perMille[seed])
        #expect(odds.count == SeedSurvival.rounds.count)
        #expect(odds.first == 1000)
        #expect(zip(odds, odds.dropFirst()).allSatisfy { $0 >= $1 })
    }

    @Test("Better seeds expect more games from the Round of 64")
    func betterSeedsPlayMore() {
        let games = (1...16).map { SeedSurvival.expectedGames(seed: $0, from: .roundOf64) }
        #expect(zip(games, games.dropFirst()).allSatisfy { $0 >= $1 })
        // Sums of the table rows: 1 seed ≈ 3.99, 16 seed ≈ 1.03.
        #expect(games[0] == Decimal(string: "3.988")!)
        #expect(games[15] == Decimal(string: "1.025")!)
    }

    @Test("Expected games are conditional on the team still being alive")
    func conditionalOnSurvival() {
        // A 12 seed rarely reaches the Sweet 16 (27 per 1,000), but one that does
        // plays that game plus a small chance of more: (27 + 4 + 1) / 27 ≈ 1.19.
        let inSweet16 = SeedSurvival.expectedGames(seed: 12, from: .sweet16)
        #expect(inSweet16 > 1)
        #expect(inSweet16 < 2)
        // The title game is always exactly one more game.
        #expect(SeedSurvival.expectedGames(seed: 1, from: .championship) == 1)
    }

    @Test("A team alive in a round the table says it never reaches still plays that game")
    func impossibleRoundStillCountsOne() {
        #expect(SeedSurvival.expectedGames(seed: 16, from: .finalFour) == 1)
    }

    // MARK: Next round

    func game(_ round: TournamentRound, _ a: UUID, _ b: UUID, status: GameStatus = .scheduled, winner: UUID? = nil) -> Game {
        Game(round: round, firstTeamID: a, secondTeamID: b, tipOff: start, status: status, winnerID: winner)
    }

    @Test("Next round: the team's unfinished game, the round after its last win, or the Round of 64 by default")
    func nextRound() {
        let team = UUID()
        let other = UUID()
        #expect(TournamentSchedule(games: []).nextRound(for: team) == .roundOf64)
        #expect(TournamentSchedule(games: [game(.roundOf64, team, other)]).nextRound(for: team) == .roundOf64)
        let wonFirst = game(.roundOf64, team, other, status: .final, winner: team)
        #expect(TournamentSchedule(games: [wonFirst]).nextRound(for: team) == .roundOf32)
        let wonTitle = game(.championship, team, other, status: .final, winner: team)
        #expect(TournamentSchedule(games: [wonTitle]).nextRound(for: team) == nil)
    }

    // MARK: Remaining games and points

    @Test("A First Four team counts its play-in game only when First Four scoring is on")
    func firstFourTeam() {
        let team = UUID()
        let schedule = TournamentSchedule(games: [game(.firstFour, team, UUID())])
        let afterWinning = SeedSurvival.expectedGames(seed: 16, from: .roundOf64)

        var withFirstFour = settings
        withFirstFour.countsFirstFour = true
        #expect(schedule.expectedRemainingGames(ncaaTeamID: team, seed: 16, settings: withFirstFour) == 1 + afterWinning / 2)
        #expect(schedule.expectedRemainingGames(ncaaTeamID: team, seed: 16, settings: settings) == afterWinning / 2)
    }

    @Test("Remaining points = points per game × expected games left")
    func remainingPoints() {
        let school = NCAATeam(name: "School", seed: 4, region: "East")
        let player = Player(name: "P", ncaaTeamID: school.id, position: .center, seasonAverages: SeasonAverages(points: 10))
        let pool = PlayerPool(players: [player], ncaaTeams: [school])
        let schedule = TournamentSchedule(games: [])

        let expected = settings.projectedPoints(for: player.seasonAverages, seed: 4)
            * SeedSurvival.expectedGames(seed: 4, from: .roundOf64)
        #expect(settings.projectedRemainingPoints(for: player, pool: pool, schedule: schedule) == expected)
    }

    @Test("Eliminated players project to 0")
    func eliminatedProjectsZero() {
        let school = NCAATeam(name: "Out", seed: 1, region: "East", isEliminated: true)
        let player = Player(name: "P", ncaaTeamID: school.id, position: .center, seasonAverages: SeasonAverages(points: 30))
        let pool = PlayerPool(players: [player], ncaaTeams: [school])
        #expect(settings.projectedRemainingPoints(for: player, pool: pool, schedule: TournamentSchedule(games: [])) == 0)
    }

    @Test("The champion projects to 0 once the title game is over")
    func championProjectsZero() {
        let school = NCAATeam(name: "Champ", seed: 1, region: "East")
        let player = Player(name: "P", ncaaTeamID: school.id, position: .center, seasonAverages: SeasonAverages(points: 30))
        let pool = PlayerPool(players: [player], ncaaTeams: [school])
        let schedule = TournamentSchedule(games: [game(.championship, school.id, UUID(), status: .final, winner: school.id)])
        #expect(settings.projectedRemainingPoints(for: player, pool: pool, schedule: schedule) == 0)
    }
}
