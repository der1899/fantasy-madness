import Foundation

public enum LeagueSettingsError: Error, Sendable, Hashable {
    case teamCountOutOfRange(Int)
    case rosterSmallerThanLineup(rosterSize: Int, starterCount: Int)
    case rosterTooLarge(rosterSize: Int, maximum: Int)
    case invalidSeedMultiplier(Decimal)
    case unlockDelayOutOfRange(Int)
}

public enum RosterError: Error, Sendable, Hashable {
    case tooManyPlayers(count: Int, maximum: Int)
    case tooManyBench(count: Int, maximum: Int)
    case duplicatePlayer(UUID)
    case unknownPlayer(UUID)
    case invalidStarterSlot(Int)
    case starterSlotFilledTwice(Int)
    case ineligibleForSlot(playerID: UUID, slot: Position)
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
