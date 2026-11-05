import Foundation

/// A fantasy team's tournament totals. Only starter points decide the standings;
/// bench points are the tiebreaker (RULES.md §5.4, §11).
public struct TeamScore: Sendable, Hashable {
    public var starterPoints: Decimal
    public var benchPoints: Decimal

    public init(starterPoints: Decimal = 0, benchPoints: Decimal = 0) {
        self.starterPoints = starterPoints
        self.benchPoints = benchPoints
    }

    public static let zero = TeamScore()
}

/// The tournament data needed to score a league.
public struct ScoringData: Sendable {
    public var ncaaTeams: [UUID: NCAATeam]
    public var players: [UUID: Player]
    public var games: [UUID: Game]
    public var stats: [PlayerGameStats]
    public var snapshots: [LineupSnapshot]

    public init(
        ncaaTeams: [NCAATeam],
        players: [Player],
        games: [Game],
        stats: [PlayerGameStats],
        snapshots: [LineupSnapshot]
    ) {
        self.ncaaTeams = Dictionary(ncaaTeams.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        self.players = Dictionary(players.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        self.games = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        self.stats = stats
        self.snapshots = snapshots
    }
}

extension LeagueSettings {
    /// Raw fantasy points for one game, before the seed multiplier (RULES.md §5.1).
    public func rawPoints(for stats: StatLine) -> Decimal {
        let values = statValues
        return Decimal(stats.points) * values.point
            + Decimal(stats.rebounds) * values.rebound
            + Decimal(stats.assists) * values.assist
            + Decimal(stats.steals) * values.steal
            + Decimal(stats.blocks) * values.block
            + Decimal(stats.turnovers) * values.turnover
    }

    /// Points for one game. The multiplier applies to the whole total, so
    /// negative stats are multiplied too (RULES.md §5.2).
    public func points(for stats: StatLine, seed: Int) -> Decimal {
        rawPoints(for: stats) * seedMultiplier.factor(forSeed: seed)
    }

    /// Projected points per game, used for draft rankings and CPU decisions
    /// (RULES.md §5.3).
    public func projectedPoints(for averages: SeasonAverages, seed: Int) -> Decimal {
        let values = statValues
        let raw = averages.points * values.point
            + averages.rebounds * values.rebound
            + averages.assists * values.assist
            + averages.steals * values.steal
            + averages.blocks * values.block
            + averages.turnovers * values.turnover
        return raw * seedMultiplier.factor(forSeed: seed)
    }

    /// Whether games in `round` count for scoring (RULES.md §9).
    public func countsForScoring(_ round: TournamentRound) -> Bool {
        round != .firstFour || countsFirstFour
    }

    /// Totals for every fantasy team that has at least one lineup snapshot.
    ///
    /// Points are recomputed from raw stats each time, so stat corrections are
    /// picked up automatically (RULES.md §5.4). Eliminated players have no new
    /// games, so they score nothing without special handling (RULES.md §8).
    public func teamScores(_ data: ScoringData) -> [UUID: TeamScore] {
        struct Key: Hashable {
            let playerID: UUID
            let gameID: UUID
        }
        var statsByKey: [Key: StatLine] = [:]
        for line in data.stats {
            statsByKey[Key(playerID: line.playerID, gameID: line.gameID)] = line.stats
        }

        var scores: [UUID: TeamScore] = [:]
        for snapshot in data.snapshots {
            // Missing data means the inputs are inconsistent; skip rather than guess.
            guard let game = data.games[snapshot.gameID],
                  countsForScoring(game.round),
                  let player = data.players[snapshot.playerID],
                  let ncaaTeam = data.ncaaTeams[player.ncaaTeamID],
                  let stats = statsByKey[Key(playerID: snapshot.playerID, gameID: snapshot.gameID)]
            else { continue }

            let gamePoints = points(for: stats, seed: ncaaTeam.seed)
            if snapshot.isStarter {
                scores[snapshot.fantasyTeamID, default: .zero].starterPoints += gamePoints
            } else {
                scores[snapshot.fantasyTeamID, default: .zero].benchPoints += gamePoints
            }
        }
        return scores
    }
}
