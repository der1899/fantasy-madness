import Foundation

/// A fantasy team in a league. Teams without an owner are CPU-managed (RULES.md §10).
public struct FantasyTeam: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public var leagueID: UUID
    public var name: String
    public var ownerUserID: UUID?
    /// 1-based position in the first round of the snake draft.
    public var draftPosition: Int

    public var isCPU: Bool { ownerUserID == nil }

    public init(id: UUID = UUID(), leagueID: UUID, name: String, ownerUserID: UUID?, draftPosition: Int) {
        self.id = id
        self.leagueID = leagueID
        self.name = name
        self.ownerUserID = ownerUserID
        self.draftPosition = draftPosition
    }
}

/// Where a rostered player sits.
public enum RosterSlot: Codable, Sendable, Hashable {
    /// Index into `LineupMode.starterPositions`. An index is needed because
    /// simple mode has two G and two F slots.
    case starter(Int)
    case bench

    public var isStarter: Bool {
        if case .starter = self { return true }
        return false
    }
}

public struct RosterEntry: Codable, Sendable, Hashable {
    public var playerID: UUID
    public var slot: RosterSlot

    public init(playerID: UUID, slot: RosterSlot) {
        self.playerID = playerID
        self.slot = slot
    }
}

/// The players on one fantasy team. Empty slots are allowed (RULES.md §2).
public struct Roster: Codable, Sendable, Hashable {
    public var teamID: UUID
    public var entries: [RosterEntry]

    public init(teamID: UUID, entries: [RosterEntry] = []) {
        self.teamID = teamID
        self.entries = entries
    }
}

/// Where a player sat on a fantasy team when their game tipped off.
/// Decides whether their points count as starter or bench points (RULES.md §5.4).
public struct LineupSnapshot: Codable, Sendable, Hashable {
    public var fantasyTeamID: UUID
    public var playerID: UUID
    public var gameID: UUID
    public var isStarter: Bool

    public init(fantasyTeamID: UUID, playerID: UUID, gameID: UUID, isStarter: Bool) {
        self.fantasyTeamID = fantasyTeamID
        self.playerID = playerID
        self.gameID = gameID
        self.isStarter = isStarter
    }
}
