import Foundation

/// A round of the NCAA tournament. Each round is one scoring period (RULES.md §6).
///
/// Encoded by name (`"firstFour"`, `"roundOf64"`, …) so API responses and the
/// database are readable. Rounds compare in tournament order.
public enum TournamentRound: String, Codable, Sendable, CaseIterable, Comparable {
    case firstFour
    case roundOf64
    case roundOf32
    case sweet16
    case elite8
    case finalFour
    case championship

    /// Position in the tournament, starting at 0 for the First Four.
    public var order: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }

    /// The round after this one, or `nil` after the championship.
    public var next: TournamentRound? {
        let index = order + 1
        return index < Self.allCases.count ? Self.allCases[index] : nil
    }

    public static func < (lhs: TournamentRound, rhs: TournamentRound) -> Bool {
        lhs.order < rhs.order
    }
}

/// A school in the tournament field.
public struct NCAATeam: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public var name: String
    /// 1–16. First Four teams use the seed they were given (RULES.md §5.2).
    public var seed: Int
    public var region: String
    public var isEliminated: Bool

    public init(id: UUID = UUID(), name: String, seed: Int, region: String, isEliminated: Bool = false) {
        self.id = id
        self.name = name
        self.seed = seed
        self.region = region
        self.isEliminated = isEliminated
    }
}

public enum GameStatus: String, Codable, Sendable {
    case scheduled
    case inProgress
    case final
}

/// One tournament game between two NCAA teams.
public struct Game: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public var round: TournamentRound
    public var firstTeamID: UUID
    public var secondTeamID: UUID
    public var tipOff: Date
    public var status: GameStatus
    public var winnerID: UUID?
    /// When the game went final. A round unlocks when its last game ends (RULES.md §6).
    public var endedAt: Date?

    public init(
        id: UUID = UUID(),
        round: TournamentRound,
        firstTeamID: UUID,
        secondTeamID: UUID,
        tipOff: Date,
        status: GameStatus = .scheduled,
        winnerID: UUID? = nil,
        endedAt: Date? = nil
    ) {
        self.id = id
        self.round = round
        self.firstTeamID = firstTeamID
        self.secondTeamID = secondTeamID
        self.tipOff = tipOff
        self.status = status
        self.winnerID = winnerID
        self.endedAt = endedAt
    }

    public func involves(_ ncaaTeamID: UUID) -> Bool {
        firstTeamID == ncaaTeamID || secondTeamID == ncaaTeamID
    }
}

/// A player's box score for one game. Updated in place when the data provider
/// sends a stat correction (RULES.md §5.4).
public struct PlayerGameStats: Codable, Sendable, Hashable {
    public var playerID: UUID
    public var gameID: UUID
    public var stats: StatLine

    public init(playerID: UUID, gameID: UUID, stats: StatLine) {
        self.playerID = playerID
        self.gameID = gameID
        self.stats = stats
    }
}
