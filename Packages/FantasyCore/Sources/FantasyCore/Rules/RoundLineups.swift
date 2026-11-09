import Foundation

/// One player's game for one fantasy team: where he sat when it tipped off
/// and what he scored.
public struct RoundLineupEntry: Sendable, Hashable {
    public var playerID: UUID
    public var gameID: UUID
    public var isStarter: Bool
    /// `nil` until the game has a box score.
    public var points: Decimal?

    public init(playerID: UUID, gameID: UUID, isStarter: Bool, points: Decimal?) {
        self.playerID = playerID
        self.gameID = gameID
        self.isStarter = isStarter
        self.points = points
    }
}

/// A fantasy team's lineup and points for one round.
public struct RoundLineup: Sendable, Hashable {
    public var round: TournamentRound
    public var score: TeamScore
    public var entries: [RoundLineupEntry]

    public init(round: TournamentRound, score: TeamScore, entries: [RoundLineupEntry]) {
        self.round = round
        self.score = score
        self.entries = entries
    }
}

extension LeagueSettings {
    /// `teamID`'s lineup for each scoring round that has started, in round
    /// order. A player's spot comes from his lineup snapshot at tip-off
    /// (RULES.md §5.4, §6), so dropped players still show for rounds they
    /// played. Rounds that don't count (the First Four with First Four scoring
    /// off, RULES.md §9) are left out. Each round's score matches `teamScores`
    /// for that round's snapshots.
    public func roundLineups(for teamID: UUID, _ data: ScoringData) -> [RoundLineup] {
        struct Key: Hashable {
            let playerID: UUID
            let gameID: UUID
        }
        var statsByKey: [Key: StatLine] = [:]
        for line in data.stats {
            statsByKey[Key(playerID: line.playerID, gameID: line.gameID)] = line.stats
        }

        var byRound: [TournamentRound: RoundLineup] = [:]
        for snapshot in data.snapshots where snapshot.fantasyTeamID == teamID {
            // Missing data means the inputs are inconsistent; skip rather than guess.
            guard let game = data.games[snapshot.gameID], countsForScoring(game.round),
                  let player = data.players[snapshot.playerID],
                  let ncaaTeam = data.ncaaTeams[player.ncaaTeamID]
            else { continue }

            let points = statsByKey[Key(playerID: snapshot.playerID, gameID: snapshot.gameID)].map {
                self.points(for: $0, seed: ncaaTeam.seed)
            }
            var lineup = byRound[game.round] ?? RoundLineup(round: game.round, score: .zero, entries: [])
            lineup.entries.append(RoundLineupEntry(playerID: player.id, gameID: game.id, isStarter: snapshot.isStarter, points: points))
            if snapshot.isStarter {
                lineup.score.starterPoints += points ?? 0
            } else {
                lineup.score.benchPoints += points ?? 0
            }
            byRound[game.round] = lineup
        }
        return TournamentRound.allCases.compactMap { byRound[$0] }
    }
}
