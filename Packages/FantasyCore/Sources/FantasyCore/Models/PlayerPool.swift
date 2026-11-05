import Foundation

/// Every player in the tournament field and the school each plays for.
/// Used by the draft, waivers, and lock checks.
public struct PlayerPool: Sendable {
    public var players: [UUID: Player]
    public var ncaaTeams: [UUID: NCAATeam]

    public init(players: [Player], ncaaTeams: [NCAATeam]) {
        self.players = Dictionary(players.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        self.ncaaTeams = Dictionary(ncaaTeams.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    public func seed(of player: Player) -> Int? {
        ncaaTeams[player.ncaaTeamID]?.seed
    }

    /// Whether the player's school is out of the tournament (RULES.md §8).
    /// Players with an unknown school are treated as eliminated.
    public func isEliminated(_ player: Player) -> Bool {
        ncaaTeams[player.ncaaTeamID]?.isEliminated ?? true
    }
}
