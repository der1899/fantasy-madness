import FantasyCore
import Fluent
import Vapor

/// Joining a league by invite code. Both routes require a logged-in user.
///
/// - `GET /invites/:code` — preview the league before joining
/// - `POST /invites/:code/join` — join with a team name
struct InviteController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let invite = routes.grouped("invites", ":code")
        invite.get(use: preview)
        invite.post("join", use: join)
    }

    @Sendable
    func preview(req: Request) async throws -> InvitePreviewResponse {
        let league = try await Self.league(for: req, on: req.db)
        try await league.$commissioner.load(on: req.db)
        return InvitePreviewResponse(
            leagueID: try league.requireID(),
            name: league.name,
            status: league.status,
            commissionerUsername: league.commissioner.username,
            settings: league.settings,
            teamCount: league.teams.count,
            canJoin: league.status == .setup && league.teams.count < league.settings.teamCount
        )
    }

    /// 409 if the league isn't in setup, is full, or the user already has a team.
    @Sendable
    func join(req: Request) async throws -> LeagueResponse {
        let userID = try req.authenticatedUserID()
        let teamName = try LeagueController.validatedName(
            try req.content.decode(JoinLeagueRequest.self).teamName,
            label: "Team name"
        )

        let leagueID = try await req.db.serializedTransaction(gate: req.application.transactionGate) { db in
            let league = try await Self.league(for: req, on: db)
            try LeagueController.requireSetup(league)
            guard !league.teams.contains(where: { $0.$owner.id == userID }) else {
                throw APIError(status: .conflict, reason: "You already have a team in this league.")
            }
            guard league.teams.count < league.settings.teamCount else {
                throw APIError(status: .conflict, reason: "This league is full.")
            }
            let leagueID = try league.requireID()
            let team = LeagueTeam(leagueID: leagueID, name: teamName, ownerID: userID, joinOrder: LeagueController.nextJoinOrder(league))
            try await team.save(on: db)
            return leagueID
        }
        return try await LeagueController.loadLeague(leagueID, on: req.db).response(for: userID)
    }

    /// The league for the code in the URL, with teams loaded, or 404.
    private static func league(for req: Request, on db: any Database) async throws -> League {
        let code = InviteCode.normalized(req.parameters.get("code") ?? "")
        guard let league = try await League.query(on: db).filter(\.$inviteCode == code).with(\.$teams).first() else {
            throw APIError(
                status: .notFound,
                reason: "That invite code isn't valid. Ask the commissioner for a new one.",
                code: APIErrorCode.invalidInvite
            )
        }
        return league
    }
}
