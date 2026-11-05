import Foundation

/// A player's raw box score for one game.
public struct StatLine: Codable, Sendable, Hashable {
    public var points: Int
    public var rebounds: Int
    public var assists: Int
    public var steals: Int
    public var blocks: Int
    public var turnovers: Int

    public init(
        points: Int = 0,
        rebounds: Int = 0,
        assists: Int = 0,
        steals: Int = 0,
        blocks: Int = 0,
        turnovers: Int = 0
    ) {
        self.points = points
        self.rebounds = rebounds
        self.assists = assists
        self.steals = steals
        self.blocks = blocks
        self.turnovers = turnovers
    }

    public static let zero = StatLine()
}

/// A player's regular-season per-game averages. Shown during the draft and
/// used for projected points (RULES.md §5.3).
public struct SeasonAverages: Codable, Sendable, Hashable {
    public var points: Decimal
    public var rebounds: Decimal
    public var assists: Decimal
    public var steals: Decimal
    public var blocks: Decimal
    public var turnovers: Decimal

    public init(
        points: Decimal = 0,
        rebounds: Decimal = 0,
        assists: Decimal = 0,
        steals: Decimal = 0,
        blocks: Decimal = 0,
        turnovers: Decimal = 0
    ) {
        self.points = points
        self.rebounds = rebounds
        self.assists = assists
        self.steals = steals
        self.blocks = blocks
        self.turnovers = turnovers
    }

    public static let zero = SeasonAverages()
}

/// Fantasy points awarded per stat, set at league setup (RULES.md §5.1).
///
/// Uses `Decimal` so equal totals compare as equal, which the tiebreaker
/// depends on (RULES.md §11).
public struct StatValues: Codable, Sendable, Hashable {
    public var point: Decimal
    public var rebound: Decimal
    public var assist: Decimal
    public var steal: Decimal
    public var block: Decimal
    public var turnover: Decimal

    public init(
        point: Decimal,
        rebound: Decimal,
        assist: Decimal,
        steal: Decimal,
        block: Decimal,
        turnover: Decimal
    ) {
        self.point = point
        self.rebound = rebound
        self.assist = assist
        self.steal = steal
        self.block = block
        self.turnover = turnover
    }

    /// The defaults from RULES.md §5.1.
    public static let standard = StatValues(
        point: 1, rebound: 1, assist: 1, steal: 1, block: 1, turnover: -1
    )
}
