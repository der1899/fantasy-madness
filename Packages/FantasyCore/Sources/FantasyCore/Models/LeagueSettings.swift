import Foundation

/// Seed multiplier settings (RULES.md §5.2).
public struct SeedMultiplier: Codable, Sendable, Hashable {
    public var isEnabled: Bool
    public var value: Decimal

    public init(isEnabled: Bool, value: Decimal) {
        self.isEnabled = isEnabled
        self.value = value
    }

    /// 0.25 to 2 in steps of 0.25. Built from integers so each value is exact.
    public static let allowedValues: [Decimal] = (1...8).map { Decimal($0) / 4 }

    /// Enabled at 0.25, so a 16 seed counts ×4.75 (RULES.md §5.2).
    public static let standard = SeedMultiplier(isEnabled: true, value: Decimal(1) / 4)

    /// The factor a player's raw points are multiplied by: 1 + (seed − 1) × value,
    /// or 1 when disabled (RULES.md §5.2).
    ///
    /// A 1 seed is always ×1, and the value controls how much each seed line
    /// below that adds. (A plain seed × value would scale every player equally
    /// and never change who's worth more — see docs/analysis/seed-multiplier.md.)
    public func factor(forSeed seed: Int) -> Decimal {
        isEnabled ? 1 + Decimal(seed - 1) * value : 1
    }
}

/// Seconds per draft pick (RULES.md §4).
public enum PickTimer: Int, Codable, Sendable, CaseIterable {
    case off = 0
    case seconds30 = 30
    case seconds45 = 45
    case seconds60 = 60
    case seconds90 = 90
    case seconds120 = 120

    public var duration: Duration? {
        self == .off ? nil : .seconds(rawValue)
    }
}

/// Everything the commissioner chooses at setup. Locks when the draft starts.
public struct LeagueSettings: Codable, Sendable, Hashable {
    public var teamCount: Int
    public var rosterSize: Int
    public var lineupMode: LineupMode
    public var statValues: StatValues
    public var seedMultiplier: SeedMultiplier
    /// Whether First Four games count for scoring (RULES.md §9).
    public var countsFirstFour: Bool
    public var pickTimer: PickTimer
    /// Minutes to wait after a round's last game ends before players unlock
    /// (RULES.md §6). 0 unlocks right away.
    public var unlockDelayMinutes: Int

    public init(
        teamCount: Int,
        rosterSize: Int,
        lineupMode: LineupMode = .strict,
        statValues: StatValues = .standard,
        seedMultiplier: SeedMultiplier = .standard,
        countsFirstFour: Bool = false,
        pickTimer: PickTimer = .seconds60,
        unlockDelayMinutes: Int = 0
    ) {
        self.teamCount = teamCount
        self.rosterSize = rosterSize
        self.lineupMode = lineupMode
        self.statValues = statValues
        self.seedMultiplier = seedMultiplier
        self.countsFirstFour = countsFirstFour
        self.pickTimer = pickTimer
        self.unlockDelayMinutes = unlockDelayMinutes
    }

    public static let teamCountRange = 2...64
    /// Up to 6 hours. The shortest real gap between rounds (late Friday to
    /// Saturday noon) is about 12 hours, so lineups always reopen before the
    /// next round.
    public static let unlockDelayRange = 0...360
    /// Leagues with more teams than this have a smaller roster cap (RULES.md §2).
    public static let largeLeagueThreshold = 16
    public static let largeLeagueMaxRosterSize = 6
    public static let defaultRosterSize = 10

    /// Default settings for a league of the given size (RULES.md §2).
    public static func defaults(teamCount: Int) -> LeagueSettings {
        let rosterSize = teamCount > largeLeagueThreshold ? largeLeagueMaxRosterSize : defaultRosterSize
        return LeagueSettings(teamCount: teamCount, rosterSize: rosterSize)
    }

    public var starterCount: Int { lineupMode.starterPositions.count }
    public var benchSize: Int { max(rosterSize - starterCount, 0) }
}
