import Foundation

/// How likely a team of each seed is to play in each round (RULES.md §5.3).
///
/// Values are per 1,000 bracket spots, Round of 64 through the championship.
/// They were measured from 1,000 `MockTournament` runs (seeds 1–1000), so they
/// match the mock. Replace them with historical NCAA rates once the live data
/// source is chosen (docs/analysis/seed-multiplier.md).
public enum SeedSurvival {
    static let rounds: [TournamentRound] = [.roundOf64, .roundOf32, .sweet16, .elite8, .finalFour, .championship]

    static let perMille: [Int: [Int]] = [
        1: [1000, 979, 843, 589, 365, 212],
        2: [1000, 963, 782, 486, 261, 136],
        3: [1000, 934, 668, 344, 170, 80],
        4: [1000, 904, 544, 209, 95, 40],
        5: [1000, 841, 415, 144, 56, 19],
        6: [1000, 770, 275, 94, 27, 7],
        7: [1000, 677, 169, 57, 14, 4],
        8: [1000, 563, 89, 32, 6, 2],
        9: [1000, 437, 63, 19, 4, 1],
        10: [1000, 323, 43, 11, 1, 0],
        11: [1000, 231, 44, 7, 1, 0],
        12: [1000, 159, 27, 4, 1, 0],
        13: [1000, 96, 15, 3, 1, 0],
        14: [1000, 66, 14, 1, 0, 0],
        15: [1000, 37, 6, 0, 0, 0],
        16: [1000, 21, 4, 0, 0, 0],
    ]

    /// Expected games, from `round` through the championship, for a team that's
    /// still alive and plays in `round`. Always at least 1: the team plays its
    /// `round` game. `round` must be the Round of 64 or later.
    public static func expectedGames(seed: Int, from round: TournamentRound) -> Decimal {
        guard let start = rounds.firstIndex(of: round),
              let odds = perMille[min(max(seed, 1), 16)],
              odds[start] > 0
        else { return 1 }

        let base = Decimal(odds[start])
        return odds[start...].reduce(Decimal(0)) { total, chance in total + Decimal(chance) / base }
    }
}

extension TournamentSchedule {
    /// The round a team plays next: its unfinished game's round, or the round
    /// after its last win. Defaults to the Round of 64 before any games exist.
    /// `nil` once the team has won the championship.
    public func nextRound(for ncaaTeamID: UUID) -> TournamentRound? {
        let teamGames = games.filter { $0.involves(ncaaTeamID) }
        if let open = teamGames.filter({ $0.status != .final }).map(\.round).min() {
            return open
        }
        guard let lastPlayed = teamGames.map(\.round).max() else { return .roundOf64 }
        return TournamentRound(rawValue: lastPlayed.rawValue + 1)
    }

    /// Expected scoring games left for a team that hasn't been eliminated
    /// (RULES.md §5.3).
    ///
    /// A team waiting on its First Four game counts that game only if First
    /// Four scoring is on, and has a 50% chance of reaching the Round of 64
    /// (both teams share a seed).
    public func expectedRemainingGames(ncaaTeamID: UUID, seed: Int, settings: LeagueSettings) -> Decimal {
        guard let round = nextRound(for: ncaaTeamID) else { return 0 }
        guard round == .firstFour else { return SeedSurvival.expectedGames(seed: seed, from: round) }

        let firstFourGame: Decimal = settings.countsFirstFour ? 1 : 0
        return firstFourGame + SeedSurvival.expectedGames(seed: seed, from: .roundOf64) / 2
    }
}

extension LeagueSettings {
    /// Projected points for the rest of the tournament: projected points per
    /// game × expected games left (RULES.md §5.3). Used for draft rankings,
    /// auto-picks, and CPU waiver claims. 0 for eliminated players.
    public func projectedRemainingPoints(for player: Player, pool: PlayerPool, schedule: TournamentSchedule) -> Decimal {
        projectedRemainingPoints(for: [player], pool: pool, schedule: schedule)[player.id] ?? 0
    }

    /// The same projection for many players at once, keyed by player ID. Works
    /// out each school's expected games once, so ranking the whole player pool
    /// stays fast.
    public func projectedRemainingPoints(
        for players: [Player],
        pool: PlayerPool,
        schedule: TournamentSchedule
    ) -> [UUID: Decimal] {
        var gamesBySchool: [UUID: Decimal] = [:]
        var result: [UUID: Decimal] = [:]
        for player in players {
            guard !pool.isEliminated(player), let seed = pool.seed(of: player) else {
                result[player.id] = 0
                continue
            }
            let games = gamesBySchool[player.ncaaTeamID] ?? {
                let games = schedule.expectedRemainingGames(ncaaTeamID: player.ncaaTeamID, seed: seed, settings: self)
                gamesBySchool[player.ncaaTeamID] = games
                return games
            }()
            result[player.id] = projectedPoints(for: player.seasonAverages, seed: seed) * games
        }
        return result
    }
}
