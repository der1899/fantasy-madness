import Foundation

/// Request and response bodies for standings and team scoring. Shared by the
/// server and the app.

public struct RoundPoints: Codable, Sendable, Hashable {
    public var round: TournamentRound
    public var starterPoints: Decimal
    public var benchPoints: Decimal

    public init(round: TournamentRound, starterPoints: Decimal, benchPoints: Decimal) {
        self.round = round
        self.starterPoints = starterPoints
        self.benchPoints = benchPoints
    }
}

/// One team's line in the standings (RULES.md §11).
public struct StandingRow: Codable, Sendable, Hashable {
    /// 1-based. Tied teams share a rank (1, 1, 3).
    public var rank: Int
    public var team: TeamResponse
    /// Decides the standings.
    public var starterPoints: Decimal
    /// The tiebreaker.
    public var benchPoints: Decimal
    /// Scoring rounds that have started, in order. Non-scoring rounds (the
    /// First Four with First Four scoring off) are left out.
    public var pointsByRound: [RoundPoints]
    /// Rostered players whose school is still in the tournament.
    public var playersAlive: Int
    /// Projected tournament points still to come from the current starters
    /// (RULES.md §5.3); only starters score.
    public var projectedPointsRemaining: Decimal

    public init(
        rank: Int, team: TeamResponse, starterPoints: Decimal, benchPoints: Decimal,
        pointsByRound: [RoundPoints], playersAlive: Int, projectedPointsRemaining: Decimal
    ) {
        self.rank = rank
        self.team = team
        self.starterPoints = starterPoints
        self.benchPoints = benchPoints
        self.pointsByRound = pointsByRound
        self.playersAlive = playersAlive
        self.projectedPointsRemaining = projectedPointsRemaining
    }
}

/// `GET /leagues/:leagueID/standings`.
public struct StandingsResponse: Codable, Sendable, Hashable {
    public var status: LeagueStatus
    /// Best first.
    public var rows: [StandingRow]
    /// Set only once the tournament is over. More than one team means the
    /// league ended in a tie (RULES.md §11).
    public var champions: [UUID]

    public init(status: LeagueStatus, rows: [StandingRow], champions: [UUID]) {
        self.status = status
        self.rows = rows
        self.champions = champions
    }
}

/// Points a player has earned for one fantasy team, including players the
/// team has since dropped (their points still count).
public struct PlayerContribution: Codable, Sendable, Hashable {
    public var player: PlayerReference
    public var starterPoints: Decimal
    public var benchPoints: Decimal
    public var isOnRoster: Bool

    public init(player: PlayerReference, starterPoints: Decimal, benchPoints: Decimal, isOnRoster: Bool) {
        self.player = player
        self.starterPoints = starterPoints
        self.benchPoints = benchPoints
        self.isOnRoster = isOnRoster
    }
}
