import Foundation

public enum LeagueSettingsError: Error, Sendable, Hashable {
    case teamCountOutOfRange(Int)
    case rosterSmallerThanLineup(rosterSize: Int, starterCount: Int)
    case rosterTooLarge(rosterSize: Int, maximum: Int)
    case invalidSeedMultiplier(Decimal)
    case unlockDelayOutOfRange(Int)

    /// A message to show the commissioner. The server and the app use the
    /// same text, so a user sees the same thing wherever the check runs.
    public var message: String {
        switch self {
        case .teamCountOutOfRange(let count):
            let range = LeagueSettings.teamCountRange
            return "Leagues need \(range.lowerBound) to \(range.upperBound) teams (you chose \(count))."
        case .rosterSmallerThanLineup(let rosterSize, let starterCount):
            return "Rosters need at least \(starterCount) players, one for each starting spot (you chose \(rosterSize))."
        case .rosterTooLarge(let rosterSize, let maximum):
            return "Leagues with more than \(LeagueSettings.largeLeagueThreshold) teams can have at most \(maximum) players per roster (you chose \(rosterSize))."
        case .invalidSeedMultiplier:
            return "The seed multiplier must be between 0.25 and 2, in steps of 0.25."
        case .unlockDelayOutOfRange(let minutes):
            let range = LeagueSettings.unlockDelayRange
            return "The unlock delay must be \(range.lowerBound) to \(range.upperBound) minutes (you chose \(minutes))."
        }
    }
}

public enum RosterError: Error, Sendable, Hashable {
    case tooManyPlayers(count: Int, maximum: Int)
    case tooManyBench(count: Int, maximum: Int)
    case duplicatePlayer(UUID)
    case unknownPlayer(UUID)
    case invalidStarterSlot(Int)
    case starterSlotFilledTwice(Int)
    case ineligibleForSlot(playerID: UUID, slot: Position)

    /// A message for users; the server logs the raw case.
    public var message: String {
        switch self {
        case .tooManyPlayers(_, let maximum): "Your roster can have at most \(maximum) players."
        case .tooManyBench(_, let maximum): "Your bench can have at most \(maximum) players. Move someone into an open starting spot."
        case .duplicatePlayer: "A player appears twice in your lineup."
        case .unknownPlayer: "A player in your lineup isn't in the tournament."
        case .invalidStarterSlot: "That starting spot doesn't exist."
        case .starterSlotFilledTwice: "Two players are in the same starting spot."
        case .ineligibleForSlot(_, let slot): "A player is in the \(slot.rawValue) spot but can't play \(slot.rawValue)."
        }
    }
}

extension LeagueSettings {
    /// Every problem with these settings. Empty means the settings are valid.
    public func validationErrors() -> [LeagueSettingsError] {
        var errors: [LeagueSettingsError] = []

        if !Self.teamCountRange.contains(teamCount) {
            errors.append(.teamCountOutOfRange(teamCount))
        }
        if rosterSize < starterCount {
            errors.append(.rosterSmallerThanLineup(rosterSize: rosterSize, starterCount: starterCount))
        }
        // RULES.md §2: leagues with more than 16 teams have at most 6 players.
        if teamCount > Self.largeLeagueThreshold && rosterSize > Self.largeLeagueMaxRosterSize {
            errors.append(.rosterTooLarge(rosterSize: rosterSize, maximum: Self.largeLeagueMaxRosterSize))
        }
        // The value only matters when the multiplier is on (RULES.md §5.2).
        if seedMultiplier.isEnabled && !SeedMultiplier.allowedValues.contains(seedMultiplier.value) {
            errors.append(.invalidSeedMultiplier(seedMultiplier.value))
        }
        if !Self.unlockDelayRange.contains(unlockDelayMinutes) {
            errors.append(.unlockDelayOutOfRange(unlockDelayMinutes))
        }
        return errors
    }

    /// Every problem with a roster under these settings. Empty means it's valid.
    ///
    /// Empty slots are allowed, and any position can sit on the bench
    /// (RULES.md §2). Checking that a player is on only one team in the league
    /// needs every roster, so that is enforced elsewhere.
    public func validationErrors(for roster: Roster, players: [UUID: Player]) -> [RosterError] {
        var errors: [RosterError] = []
        let slots = lineupMode.starterPositions

        if roster.entries.count > rosterSize {
            errors.append(.tooManyPlayers(count: roster.entries.count, maximum: rosterSize))
        }
        let benchCount = roster.entries.count(where: { !$0.slot.isStarter })
        if benchCount > benchSize {
            errors.append(.tooManyBench(count: benchCount, maximum: benchSize))
        }

        var seenPlayers: Set<UUID> = []
        var filledSlots: Set<Int> = []
        for entry in roster.entries {
            if !seenPlayers.insert(entry.playerID).inserted {
                errors.append(.duplicatePlayer(entry.playerID))
            }
            let player = players[entry.playerID]
            if player == nil {
                errors.append(.unknownPlayer(entry.playerID))
            }
            guard case .starter(let index) = entry.slot else { continue }

            guard slots.indices.contains(index) else {
                errors.append(.invalidStarterSlot(index))
                continue
            }
            if !filledSlots.insert(index).inserted {
                errors.append(.starterSlotFilledTwice(index))
            }
            if let player, !player.position.canFill(slots[index]) {
                errors.append(.ineligibleForSlot(playerID: player.id, slot: slots[index]))
            }
        }
        return errors
    }
}
