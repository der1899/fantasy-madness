import Foundation

/// How CPU-managed teams run themselves (RULES.md §10). The same rules as human
/// teams apply: CPU teams can't touch locked players.
extension LeagueSettings {
    /// The CPU team's best lineup: starts the highest-projected players it can
    /// (RULES.md §5.3). Locked players stay where they are.
    ///
    /// Filling every open starter slot comes first, so the bench never holds
    /// more players than it's allowed to. Among lineups that fill the same
    /// number of slots, the one with the most projected points wins.
    /// Eliminated players count as zero projected points.
    public func cpuLineup(
        for roster: Roster,
        pool: PlayerPool,
        schedule: TournamentSchedule,
        at now: Date
    ) -> Roster {
        let slots = lineupMode.starterPositions
        var locked: [RosterEntry] = []
        var movable: [(player: Player, points: Decimal)] = []

        for entry in roster.entries {
            guard let player = pool.players[entry.playerID] else {
                locked.append(entry)  // Unknown players are left alone.
                continue
            }
            if schedule.isLocked(player, at: now, settings: self) {
                locked.append(entry)
            } else {
                let points = pool.isEliminated(player)
                    ? 0
                    : projectedPoints(for: player.seasonAverages, seed: pool.seed(of: player) ?? 0)
                movable.append((player, points))
            }
        }
        // Highest projections first, so ties in the search keep better players.
        movable.sort { ($0.points, $1.player.name) > ($1.points, $0.player.name) }

        let lockedSlots = Set(locked.compactMap { entry -> Int? in
            if case .starter(let index) = entry.slot { return index }
            return nil
        })
        let openSlots = slots.indices.filter { !lockedSlots.contains($0) }

        // Small exhaustive search: at most 5 slots, and each slot only has a few
        // eligible players.
        var best: (filled: Int, points: Decimal, assignment: [Int: Int]) = (0, 0, [:])
        var current: [Int: Int] = [:]  // slot index → movable index
        var used = Set<Int>()

        func search(_ position: Int, filled: Int, points: Decimal) {
            if position == openSlots.count {
                if filled > best.filled || (filled == best.filled && points > best.points) {
                    best = (filled, points, current)
                }
                return
            }
            let slotIndex = openSlots[position]
            for (index, candidate) in movable.enumerated()
            where !used.contains(index) && candidate.player.position.canFill(slots[slotIndex]) {
                used.insert(index)
                current[slotIndex] = index
                search(position + 1, filled: filled + 1, points: points + candidate.points)
                current[slotIndex] = nil
                used.remove(index)
            }
            search(position + 1, filled: filled, points: points)  // leave this slot empty
        }
        search(0, filled: 0, points: 0)

        let starters = Dictionary(uniqueKeysWithValues: best.assignment.map { ($1, $0) })  // movable index → slot
        var entries = locked
        for (index, candidate) in movable.enumerated() {
            let slot: RosterSlot = starters[index].map { .starter($0) } ?? .bench
            entries.append(RosterEntry(playerID: candidate.player.id, slot: slot))
        }
        return Roster(teamID: roster.teamID, entries: entries)
    }

    /// The CPU team's roster after dropping eliminated players who aren't
    /// locked (RULES.md §8, §10).
    public func cpuDropEliminated(
        from roster: Roster,
        pool: PlayerPool,
        schedule: TournamentSchedule,
        at now: Date
    ) -> Roster {
        var roster = roster
        roster.entries.removeAll { entry in
            guard let player = pool.players[entry.playerID] else { return false }
            return pool.isEliminated(player) && !schedule.isLocked(player, at: now, settings: self)
        }
        return roster
    }

    /// Ranked waiver claims for a CPU team's open roster spots: the available
    /// players who fit the roster with the most projected points for the rest
    /// of the tournament (RULES.md §5.3).
    ///
    /// Makes 3 claims per open spot, so the team still fills its roster when
    /// teams ahead of it take some of the same players. Claims past the roster
    /// limit simply fail in the batch.
    public func cpuClaims(
        for roster: Roster,
        available: [Player],
        pool: PlayerPool,
        schedule: TournamentSchedule,
        submittedAt: Date
    ) -> [WaiverClaim] {
        let openSpots = rosterSize - roster.entries.count
        guard openSpots > 0 else { return [] }

        let candidates = available.filter { !pool.isEliminated($0) && placement(for: $0, in: roster) != nil }
        let projections = projectedRemainingPoints(for: candidates, pool: pool, schedule: schedule)
        let ranked = candidates
            .map { player in (player, projections[player.id] ?? 0) }
            .sorted { ($0.1, $1.0.name) > ($1.1, $0.0.name) }
            .prefix(openSpots * 3)

        return ranked.enumerated().map { index, entry in
            WaiverClaim(teamID: roster.teamID, addPlayerID: entry.0.id, submittedAt: submittedAt, rank: index + 1)
        }
    }
}
