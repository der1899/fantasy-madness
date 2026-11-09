import FantasyCore
import Foundation

/// One lineup change offered from a position badge, and the lineup it makes.
nonisolated struct LineupMove: Identifiable, Equatable, Sendable {
    let title: String
    let lineup: LineupDraft
    var id: String { title }
}

nonisolated extension LineupDraft {
    /// The moves offered for one player (RULES.md §2, §6). A bench player can
    /// start in any slot he can play; a starter can swap with a bench player,
    /// move to another slot, or go to the bench. Only lineups FantasyCore
    /// accepts are offered, so a full bench means no plain "Move to Bench".
    /// Locked players have no moves.
    func moves(for playerID: UUID, settings: LeagueSettings, teamID: UUID) -> [LineupMove] {
        guard let mover = players.first(where: { $0.player.id == playerID }), !mover.isLocked else { return [] }
        var options: [(String, LineupDraft)] = []
        func option(_ title: String, _ change: (inout LineupDraft) -> Void) {
            var lineup = self
            change(&lineup)
            options.append((title, lineup))
        }

        if let current = slots[playerID] {
            for benchPlayer in bench where !benchPlayer.isLocked && benchPlayer.player.position.canFill(starterPositions[current]) {
                option("Swap with \(benchPlayer.player.name) (\(benchPlayer.player.position.rawValue))") {
                    $0.move(benchPlayer.player.id, to: current)
                }
            }
            for slot in starterPositions.indices where slot != current && candidates(for: slot).contains(where: { $0.player.id == playerID }) {
                let position = starterPositions[slot].rawValue
                if let occupant = player(in: slot) {
                    let swaps = occupant.player.position.canFill(starterPositions[current])
                    option("Move to \(position), \(swaps ? "swapping with" : "benching") \(occupant.player.name)") { $0.move(playerID, to: slot) }
                } else {
                    option("Move to \(position)") { $0.move(playerID, to: slot) }
                }
            }
            option("Move to Bench") { $0.moveToBench(playerID) }
        } else {
            for slot in starterPositions.indices where candidates(for: slot).contains(where: { $0.player.id == playerID }) {
                let position = starterPositions[slot].rawValue
                let title = player(in: slot).map { "Start at \(position), replacing \($0.player.name)" } ?? "Start at \(position)"
                option(title) { $0.move(playerID, to: slot) }
            }
        }
        return accepted(options, settings: settings, teamID: teamID)
    }

    /// The bench players who could start in an empty `slot`.
    func moves(intoEmpty slot: Int, settings: LeagueSettings, teamID: UUID) -> [LineupMove] {
        guard player(in: slot) == nil else { return [] }
        let options = candidates(for: slot).filter { slots[$0.player.id] == nil }.map { candidate in
            var lineup = self
            lineup.move(candidate.player.id, to: slot)
            return ("Start \(candidate.player.name) (\(candidate.player.position.rawValue))", lineup)
        }
        return accepted(options, settings: settings, teamID: teamID)
    }

    /// Why a player's badge has no moves, e.g. "No bench player can play SG."
    /// Only meaningful when `moves(for:)` is empty.
    func noMovesMessage(for playerID: UUID) -> String {
        guard let mover = players.first(where: { $0.player.id == playerID }), !mover.isLocked else {
            return "Locked until the round ends."
        }
        if let slot = slots[playerID] {
            return noBenchPlayerMessage(for: slot)
        }
        return "The starters he could replace are locked."
    }

    /// Why an empty slot's badge has no moves.
    func noMovesMessage(intoEmpty slot: Int) -> String {
        noBenchPlayerMessage(for: slot)
    }

    private func noBenchPlayerMessage(for slot: Int) -> String {
        let position = starterPositions[slot]
        let fits = bench.filter { $0.player.position.canFill(position) }
        return fits.isEmpty ? "No bench player can play \(position.rawValue)." : "The bench players who can play \(position.rawValue) are locked."
    }

    /// The roster with this lineup's slots, for showing a move before the
    /// server confirms it.
    func applied(to team: TeamDetailResponse) -> TeamDetailResponse {
        var team = team
        for index in team.players.indices {
            team.players[index].starterIndex = slots[team.players[index].player.id]
        }
        return team
    }

    /// Changed lineups FantasyCore accepts, without repeated titles (simple
    /// lineups have two G and two F slots).
    private func accepted(_ options: [(String, LineupDraft)], settings: LeagueSettings, teamID: UUID) -> [LineupMove] {
        var seen = Set<String>()
        return options.compactMap { title, lineup in
            guard lineup.slots != slots, lineup.problems(settings: settings, teamID: teamID).isEmpty,
                  seen.insert(title).inserted else { return nil }
            return LineupMove(title: title, lineup: lineup)
        }
    }
}
