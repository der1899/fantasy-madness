import Foundation

/// Request and response bodies for `/leagues`. Shared by the server and the app.

/// Where a league is in its life.
public enum LeagueStatus: String, Codable, Sendable, CaseIterable {
    /// Teams can join and the commissioner can change settings.
    case setup
    /// Settings are locked (RULES.md §1).
    case drafting
    case active
    case complete
}

public struct CreateLeagueRequest: Codable, Sendable, Hashable {
    public var name: String
    /// The commissioner's own team name.
    public var teamName: String
    /// Defaults to `LeagueSettings.defaults(teamCount: 10)` when omitted.
    public var settings: LeagueSettings?

    public init(name: String, teamName: String, settings: LeagueSettings? = nil) {
        self.name = name
        self.teamName = teamName
        self.settings = settings
    }

    public static let nameLengthRange = 1...50
}

public struct JoinLeagueRequest: Codable, Sendable, Hashable {
    public var teamName: String

    public init(teamName: String) {
        self.teamName = teamName
    }
}

public struct UpdateSettingsRequest: Codable, Sendable, Hashable {
    public var settings: LeagueSettings

    public init(settings: LeagueSettings) {
        self.settings = settings
    }
}

public struct TeamResponse: Codable, Sendable, Hashable {
    public var id: UUID
    public var name: String
    /// `nil` for CPU teams.
    public var ownerUserID: UUID?
    public var isCPU: Bool
    /// Set when the draft starts (RULES.md §4).
    public var draftPosition: Int?

    public init(id: UUID, name: String, ownerUserID: UUID?, draftPosition: Int?) {
        self.id = id
        self.name = name
        self.ownerUserID = ownerUserID
        self.isCPU = ownerUserID == nil
        self.draftPosition = draftPosition
    }
}

/// A league as its members see it.
public struct LeagueResponse: Codable, Sendable, Hashable {
    public var id: UUID
    public var name: String
    public var status: LeagueStatus
    public var commissionerUserID: UUID
    public var settings: LeagueSettings
    public var teams: [TeamResponse]
    /// Share this so others can join (`POST /invites/:code/join`). Only sent
    /// to the commissioner; `nil` for everyone else.
    public var inviteCode: String?

    public init(
        id: UUID,
        name: String,
        status: LeagueStatus,
        commissionerUserID: UUID,
        settings: LeagueSettings,
        teams: [TeamResponse],
        inviteCode: String?
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.commissionerUserID = commissionerUserID
        self.settings = settings
        self.teams = teams
        self.inviteCode = inviteCode
    }
}

/// What someone with an invite code sees before joining (`GET /invites/:code`).
/// Leaves out the member list and the invite code itself.
public struct InvitePreviewResponse: Codable, Sendable, Hashable {
    public var leagueID: UUID
    public var name: String
    public var status: LeagueStatus
    public var commissionerUsername: String
    public var settings: LeagueSettings
    public var teamCount: Int
    /// True while the league is in setup and has open spots.
    public var canJoin: Bool

    public init(
        leagueID: UUID,
        name: String,
        status: LeagueStatus,
        commissionerUsername: String,
        settings: LeagueSettings,
        teamCount: Int,
        canJoin: Bool
    ) {
        self.leagueID = leagueID
        self.name = name
        self.status = status
        self.commissionerUsername = commissionerUsername
        self.settings = settings
        self.teamCount = teamCount
        self.canJoin = canJoin
    }
}

/// Invite code format: 8 characters, without look-alikes (0/O, 1/I/L).
public enum InviteCode {
    public static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    public static let length = 8

    public static func generate<G: RandomNumberGenerator>(using generator: inout G) -> String {
        String((0..<length).map { _ in alphabet.randomElement(using: &generator) ?? "A" })
    }

    /// Uppercased and trimmed, so codes typed in lowercase still work.
    public static func normalized(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}
