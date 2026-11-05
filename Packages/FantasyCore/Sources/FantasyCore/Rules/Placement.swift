import Foundation

extension LeagueSettings {
    /// Where a newly drafted or added player goes: the first empty starter slot
    /// they can fill, otherwise the bench. `nil` if the roster has no room.
    public func placement(for player: Player, in roster: Roster) -> RosterSlot? {
        guard roster.entries.count < rosterSize else { return nil }

        let filledSlots = Set(roster.entries.compactMap { entry -> Int? in
            if case .starter(let index) = entry.slot { return index }
            return nil
        })
        for (index, slot) in lineupMode.starterPositions.enumerated()
        where !filledSlots.contains(index) && player.position.canFill(slot) {
            return .starter(index)
        }

        let benchCount = roster.entries.count(where: { !$0.slot.isStarter })
        return benchCount < benchSize ? .bench : nil
    }

    /// The available player with the most projected points for the rest of the
    /// tournament (RULES.md §5.3), preferring players who fill an empty starter
    /// slot. Used for draft auto-picks (RULES.md §4).
    ///
    /// Eliminated players are skipped. Ties go to the player whose name sorts
    /// first, so results are repeatable.
    public func bestAvailable(
        _ candidates: [Player],
        for roster: Roster,
        in pool: PlayerPool,
        schedule: TournamentSchedule
    ) -> Player? {
        var bestStarter: (player: Player, points: Decimal)?
        var bestBench: (player: Player, points: Decimal)?
        let projections = projectedRemainingPoints(for: candidates, pool: pool, schedule: schedule)

        for player in candidates where !pool.isEliminated(player) {
            guard let slot = placement(for: player, in: roster) else { continue }

            let points = projections[player.id] ?? 0
            if slot.isStarter {
                if Self.isBetter(player, points, than: bestStarter) { bestStarter = (player, points) }
            } else {
                if Self.isBetter(player, points, than: bestBench) { bestBench = (player, points) }
            }
        }
        return (bestStarter ?? bestBench)?.player
    }

    private static func isBetter(_ player: Player, _ points: Decimal, than current: (player: Player, points: Decimal)?) -> Bool {
        guard let current else { return true }
        if points != current.points { return points > current.points }
        return player.name < current.player.name
    }
}
