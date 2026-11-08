import FantasyCore
import Foundation

/// A lineup being edited before it's saved (RULES.md §2, §6).
///
/// Moving a player into a filled slot swaps the two when the other player can
/// play the slot being left, and benches him otherwise. Locked players never
/// move. Checks use FantasyCore's rules, the same ones the server applies.
nonisolated struct LineupDraft: Equatable, Sendable {
    let starterPositions: [Position]
    let players: [RosterPlayer]
    /// Player → starter slot. Missing means the bench.
    private(set) var slots: [UUID: Int]

    init(team: TeamDetailResponse) {
        starterPositions = team.starterPositions
        players = team.players
        slots = Dictionary(uniqueKeysWithValues: team.players.compactMap { player in
            player.starterIndex.map { (player.player.id, $0) }
        })
    }

    /// Whether anything differs from the lineup as loaded.
    var hasChanges: Bool {
        players.contains { slots[$0.player.id] != $0.starterIndex }
    }

    func player(in slot: Int) -> RosterPlayer? {
        players.first { slots[$0.player.id] == slot }
    }

    var bench: [RosterPlayer] {
        players.filter { slots[$0.player.id] == nil }
    }

    func isLocked(_ playerID: UUID) -> Bool {
        players.first { $0.player.id == playerID }?.isLocked ?? false
    }

    /// Unlocked players who can play `slot`, other than whoever is there now.
    func candidates(for slot: Int) -> [RosterPlayer] {
        guard starterPositions.indices.contains(slot), player(in: slot)?.isLocked != true else { return [] }
        let position = starterPositions[slot]
        return players.filter { !$0.isLocked && slots[$0.player.id] != slot && $0.player.position.canFill(position) }
    }

    /// Puts `playerID` in `slot`; whoever was there swaps or goes to the bench.
    mutating func move(_ playerID: UUID, to slot: Int) {
        guard candidates(for: slot).contains(where: { $0.player.id == playerID }) else { return }
        let leaving = slots[playerID]
        if let current = player(in: slot) {
            if let leaving, current.player.position.canFill(starterPositions[leaving]) {
                slots[current.player.id] = leaving
            } else {
                slots[current.player.id] = nil
            }
        }
        slots[playerID] = slot
    }

    mutating func moveToBench(_ playerID: UUID) {
        guard !isLocked(playerID) else { return }
        slots[playerID] = nil
    }

    /// Back to the lineup as loaded.
    mutating func reset() {
        slots = Dictionary(uniqueKeysWithValues: players.compactMap { player in
            player.starterIndex.map { (player.player.id, $0) }
        })
    }

    var request: LineupRequest {
        LineupRequest(entries: players.map { .init(playerID: $0.player.id, starterIndex: slots[$0.player.id]) })
    }

    /// Problems FantasyCore finds, e.g. too many on the bench. Empty means
    /// the server should accept it.
    func problems(settings: LeagueSettings, teamID: UUID) -> [String] {
        let roster = Roster(teamID: teamID, entries: players.map { player in
            RosterEntry(playerID: player.player.id, slot: slots[player.player.id].map(RosterSlot.starter) ?? .bench)
        })
        let pool = Dictionary(uniqueKeysWithValues: players.map { player in
            (player.player.id, Player(id: player.player.id, name: player.player.name, ncaaTeamID: player.player.school.id,
                                      position: player.player.position, seasonAverages: player.player.seasonAverages))
        })
        return settings.validationErrors(for: roster, players: pool).map(\.message)
    }
}
