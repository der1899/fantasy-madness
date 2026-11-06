import Foundation

/// Request and response bodies for team rosters and waivers. Shared by the
/// server and the app.

/// A player on a roster, with where he sits and whether he can move.
public struct RosterPlayer: Codable, Sendable, Hashable {
    public var player: PlayerSummary
    /// Index into `TeamDetailResponse.starterPositions`; `nil` on the bench.
    public var starterIndex: Int?
    /// Locked players can't be moved, dropped, or traded for (RULES.md §6).
    public var isLocked: Bool

    public init(player: PlayerSummary, starterIndex: Int?, isLocked: Bool) {
        self.player = player
        self.starterIndex = starterIndex
        self.isLocked = isLocked
    }
}

/// `GET /leagues/:leagueID/teams/:teamID`.
public struct TeamDetailResponse: Codable, Sendable, Hashable {
    public var team: TeamResponse
    /// The league's starting slots in order (RULES.md §2).
    public var starterPositions: [Position]
    public var players: [RosterPlayer]
    public var openSpots: Int
    /// Points each player has earned for this team, most first, including
    /// players since dropped.
    public var contributions: [PlayerContribution]

    public init(
        team: TeamResponse, starterPositions: [Position], players: [RosterPlayer], openSpots: Int,
        contributions: [PlayerContribution] = []
    ) {
        self.team = team
        self.starterPositions = starterPositions
        self.players = players
        self.openSpots = openSpots
        self.contributions = contributions
    }
}

/// `PUT /leagues/:leagueID/teams/:teamID/lineup`: every player on the roster,
/// each with a starter slot or the bench. Only moves; adds and drops have
/// their own routes.
public struct LineupRequest: Codable, Sendable, Hashable {
    public struct Entry: Codable, Sendable, Hashable {
        public var playerID: UUID
        /// `nil` for the bench.
        public var starterIndex: Int?

        public init(playerID: UUID, starterIndex: Int?) {
            self.playerID = playerID
            self.starterIndex = starterIndex
        }
    }

    public var entries: [Entry]

    public init(entries: [Entry]) {
        self.entries = entries
    }
}

public struct DropPlayerRequest: Codable, Sendable, Hashable {
    public var playerID: UUID

    public init(playerID: UUID) {
        self.playerID = playerID
    }
}

/// An instant pickup, or a waiver claim: add a player, optionally dropping one.
public struct AddPlayerRequest: Codable, Sendable, Hashable {
    public var playerID: UUID
    public var dropPlayerID: UUID?

    public init(playerID: UUID, dropPlayerID: UUID? = nil) {
        self.playerID = playerID
        self.dropPlayerID = dropPlayerID
    }
}

/// `PUT /leagues/:leagueID/waiver-claims/order`: all of the team's pending
/// claims, best first.
public struct ClaimOrderRequest: Codable, Sendable, Hashable {
    public var claimIDs: [UUID]

    public init(claimIDs: [UUID]) {
        self.claimIDs = claimIDs
    }
}

public enum ClaimStatus: String, Codable, Sendable, CaseIterable {
    case pending
    case awarded
    case failed
}

public struct PlayerReference: Codable, Sendable, Hashable {
    public var id: UUID
    public var name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

public struct WaiverClaimResponse: Codable, Sendable, Hashable {
    public var id: UUID
    public var teamID: UUID
    public var addPlayer: PlayerReference
    public var dropPlayer: PlayerReference?
    /// The team's own ranking; 1 is tried first.
    public var rank: Int?
    public var submittedAt: Date
    public var status: ClaimStatus
    /// Why a failed claim failed, written for users.
    public var failureReason: String?
    public var processedAt: Date?

    public init(
        id: UUID, teamID: UUID, addPlayer: PlayerReference, dropPlayer: PlayerReference?, rank: Int?,
        submittedAt: Date, status: ClaimStatus, failureReason: String?, processedAt: Date?
    ) {
        self.id = id
        self.teamID = teamID
        self.addPlayer = addPlayer
        self.dropPlayer = dropPlayer
        self.rank = rank
        self.submittedAt = submittedAt
        self.status = status
        self.failureReason = failureReason
        self.processedAt = processedAt
    }
}

/// `GET /leagues/:leagueID/waivers`.
public struct WaiversResponse: Codable, Sendable, Hashable {
    /// Who gets first pick in the next batch (RULES.md §7).
    public var order: [TeamResponse]
    public var lastRunAt: Date?
    /// The requesting user's pending claims, in the order they'll be tried.
    public var myClaims: [WaiverClaimResponse]
    /// Every claim decided in the most recent batch, visible to all members.
    public var lastResults: [WaiverClaimResponse]

    public init(order: [TeamResponse], lastRunAt: Date?, myClaims: [WaiverClaimResponse], lastResults: [WaiverClaimResponse]) {
        self.order = order
        self.lastRunAt = lastRunAt
        self.myClaims = myClaims
        self.lastResults = lastResults
    }
}

extension WaiverFailure {
    /// A message for users; the server logs the raw case.
    public var message: String {
        switch self {
        case .unknownTeam: "That team isn't in this league."
        case .unknownPlayer: "Player not found."
        case .playerAlreadyOwned: "Another team already has that player."
        case .playerEliminated: "That player's team has been eliminated."
        case .dropPlayerNotOnRoster: "The player you meant to drop is no longer on your roster."
        case .noRosterSpot: "Your roster has no open spot that player can fill."
        }
    }
}

extension APIErrorCode {
    /// A roster change or claim was refused; `reason` says why.
    public static let rosterRejected = "roster_rejected"
    /// The player is in a drop wait; submit a waiver claim instead.
    public static let claimOnly = "claim_only"
}
