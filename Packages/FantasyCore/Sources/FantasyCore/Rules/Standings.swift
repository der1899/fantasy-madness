import Foundation

/// One row of the league standings.
public struct Standing: Sendable, Hashable {
    public var teamID: UUID
    /// 1-based. Tied teams share a rank, and the next rank is skipped (1, 1, 3).
    public var rank: Int
    public var score: TeamScore

    public init(teamID: UUID, rank: Int, score: TeamScore) {
        self.teamID = teamID
        self.rank = rank
        self.score = score
    }
}

public enum Standings {
    /// Ranks teams by starter points, then bench points (RULES.md §11).
    /// Teams with no score yet are ranked with zero points. Fully tied teams
    /// share a rank and are listed in draft order.
    public static func rank(teams: [FantasyTeam], scores: [UUID: TeamScore]) -> [Standing] {
        let sorted = teams.sorted { lhs, rhs in
            let left = scores[lhs.id] ?? .zero
            let right = scores[rhs.id] ?? .zero
            if left.starterPoints != right.starterPoints {
                return left.starterPoints > right.starterPoints
            }
            if left.benchPoints != right.benchPoints {
                return left.benchPoints > right.benchPoints
            }
            return lhs.draftPosition < rhs.draftPosition
        }

        var standings: [Standing] = []
        for (index, team) in sorted.enumerated() {
            let score = scores[team.id] ?? .zero
            let rank: Int
            if let previous = standings.last, previous.score == score {
                rank = previous.rank
            } else {
                rank = index + 1
            }
            standings.append(Standing(teamID: team.id, rank: rank, score: score))
        }
        return standings
    }

    /// The team(s) in first place. More than one means the league ends in a
    /// tie (RULES.md §11).
    public static func champions(_ standings: [Standing]) -> [UUID] {
        standings.filter { $0.rank == 1 }.map(\.teamID)
    }
}
