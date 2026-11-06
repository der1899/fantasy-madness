import Foundation

/// Request and response bodies for `/leagues/:leagueID/draft`. Shared by the
/// server and the app.

public struct MakePickRequest: Codable, Sendable, Hashable {
    public var playerID: UUID

    public init(playerID: UUID) {
        self.playerID = playerID
    }
}

public struct DraftPickResponse: Codable, Sendable, Hashable {
    public var slot: DraftSlot
    /// `nil` when the pick was skipped because no player fit (RULES.md §4).
    public var playerID: UUID?
    public var playerName: String?
    public var isAutoPick: Bool
    public var pickedAt: Date?

    public init(slot: DraftSlot, playerID: UUID?, playerName: String?, isAutoPick: Bool, pickedAt: Date?) {
        self.slot = slot
        self.playerID = playerID
        self.playerName = playerName
        self.isAutoPick = isAutoPick
        self.pickedAt = pickedAt
    }
}

/// The draft room: order, picks so far, and who's on the clock.
///
/// WEBSOCKETS: the app polls `GET /leagues/:leagueID/draft` every few seconds
/// for now. Websockets add event types here (`pickMade`, `onTheClock`,
/// `draftComplete`); keep this full response for the first load and reconnects.
public struct DraftResponse: Codable, Sendable, Hashable {
    public var status: LeagueStatus
    /// Teams in first-round order (draft position 1 first).
    public var teams: [TeamResponse]
    public var rounds: Int
    public var picks: [DraftPickResponse]
    /// `nil` before the draft starts and after it ends.
    public var currentPick: DraftSlot?
    /// When the team on the clock gets an auto-pick. `nil` with no pick timer.
    public var pickDeadline: Date?
    public var isComplete: Bool

    public init(
        status: LeagueStatus,
        teams: [TeamResponse],
        rounds: Int,
        picks: [DraftPickResponse],
        currentPick: DraftSlot?,
        pickDeadline: Date?,
        isComplete: Bool
    ) {
        self.status = status
        self.teams = teams
        self.rounds = rounds
        self.picks = picks
        self.currentPick = currentPick
        self.pickDeadline = pickDeadline
        self.isComplete = isComplete
    }
}

extension APIErrorCode {
    /// A pick or draft action was refused; `reason` says why.
    public static let draftRejected = "draft_rejected"
    public static let tournamentStarted = "tournament_started"
}
