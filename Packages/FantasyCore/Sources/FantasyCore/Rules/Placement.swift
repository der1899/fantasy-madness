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

    /// Whether `player` has a place on `roster` (RULES.md §4): an empty starter
    /// slot he can fill, or an open bench spot. The draft only allows these picks.
    public func canPlace(_ player: Player, in roster: Roster) -> Bool {
        placement(for: player, in: roster) != nil
    }

    /// The positions a new player could fill on `roster`: `nil` while the bench
    /// has room, since any position fits there. Once the bench is full, only the
    /// open starter slots' positions, without repeats; empty when the roster
    /// is full.
    public func openPositions(in roster: Roster) -> [Position]? {
        let benchCount = roster.entries.count(where: { !$0.slot.isStarter })
        if roster.entries.count < rosterSize, benchCount < benchSize { return nil }
        guard roster.entries.count < rosterSize else { return [] }

        let filledSlots = Set(roster.entries.compactMap { entry -> Int? in
            if case .starter(let index) = entry.slot { return index }
            return nil
        })
        var open: [Position] = []
        for (index, slot) in lineupMode.starterPositions.enumerated() where !filledSlots.contains(index) && !open.contains(slot) {
            open.append(slot)
        }
        return open
    }

    /// The roster with `player` added (RULES.md §7): in the first empty starter
    /// slot he can fill, otherwise on the bench.
    ///
    /// If the bench is full but a starting spot is open that he can't play, a
    /// bench player who can play it moves up (the first one listed), and the
    /// new player takes his bench spot. `nil` if there's still no room.
    public func adding(_ player: Player, to roster: Roster, pool: PlayerPool) -> Roster? {
        var roster = roster
        if let slot = placement(for: player, in: roster) {
            roster.entries.append(RosterEntry(playerID: player.id, slot: slot))
            return roster
        }
        guard roster.entries.count < rosterSize else { return nil }

        let filledSlots = Set(roster.entries.compactMap { entry -> Int? in
            if case .starter(let index) = entry.slot { return index }
            return nil
        })
        for (index, slot) in lineupMode.starterPositions.enumerated() where !filledSlots.contains(index) {
            guard let benchIndex = roster.entries.firstIndex(where: { entry in
                !entry.slot.isStarter && (pool.players[entry.playerID]?.position.canFill(slot) ?? false)
            }) else { continue }
            roster.entries[benchIndex].slot = .starter(index)
            roster.entries.append(RosterEntry(playerID: player.id, slot: .bench))
            return roster
        }
        return nil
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
