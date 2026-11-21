import FantasyCore
import Vapor

/// Team rosters (RULES.md §2, §6, §7). Members can view any team; only the
/// owner can change one, and only after the draft.
///
/// - `GET /leagues/:leagueID/teams/:teamID`
/// - `GET /leagues/:leagueID/teams/:teamID/rounds` — lineup and points by round
/// - `PUT /leagues/:leagueID/teams/:teamID/lineup`
/// - `POST /leagues/:leagueID/teams/:teamID/drop`
/// - `POST /leagues/:leagueID/teams/:teamID/add` — instant pickup
struct TeamController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let team = routes.grouped("leagues", ":leagueID", "teams", ":teamID")
        team.get(use: show)
        team.get("rounds", use: rounds)
        team.put("lineup", use: setLineup)
        team.post("drop", use: drop)
        team.post("add", use: add)
    }

    @Sendable
    func show(req: Request) async throws -> TeamDetailResponse {
        try await req.application.rosters.team(
            Self.teamID(req), leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(),
            now: req.application.tournamentClock.now, on: req.db
        )
    }

    @Sendable
    func rounds(req: Request) async throws -> TeamRoundsResponse {
        let league = try await LeagueRosters.load(leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(), on: req.db)
        let teamID = try Self.teamID(req)
        guard league.rosters[teamID] != nil else { throw APIError(status: .notFound, reason: "Team not found.") }
        let snapshots = try await LeagueStandings.snapshots(for: league, on: req.db)
        return LeagueStandings.rounds(of: teamID, in: league, snapshots: snapshots)
    }

    @Sendable
    func setLineup(req: Request) async throws -> TeamDetailResponse {
        try await req.application.rosters.setLineup(
            req.content.decode(LineupRequest.self), teamID: Self.teamID(req), leagueID: LeagueController.leagueID(req),
            userID: req.authenticatedUserID(), now: req.application.tournamentClock.now, on: req.db
        )
    }

    @Sendable
    func drop(req: Request) async throws -> TeamDetailResponse {
        try await req.application.rosters.drop(
            req.content.decode(DropPlayerRequest.self).playerID, teamID: Self.teamID(req), leagueID: LeagueController.leagueID(req),
            userID: req.authenticatedUserID(), now: req.application.tournamentClock.now, on: req.db
        )
    }

    @Sendable
    func add(req: Request) async throws -> TeamDetailResponse {
        try await req.application.rosters.add(
            req.content.decode(AddPlayerRequest.self), teamID: Self.teamID(req), leagueID: LeagueController.leagueID(req),
            userID: req.authenticatedUserID(), now: req.application.tournamentClock.now, on: req.db
        )
    }

    static func teamID(_ req: Request) throws -> UUID {
        guard let id = req.parameters.get("teamID", as: UUID.self) else {
            throw APIError(status: .notFound, reason: "Team not found.")
        }
        return id
    }
}

/// Waiver claims and results (RULES.md §7). Claims are always for the user's
/// own team.
///
/// - `GET /leagues/:leagueID/waivers` — order, your pending claims, last results
/// - `GET /leagues/:leagueID/waiver-claims` — your pending claims
/// - `POST /leagues/:leagueID/waiver-claims`
/// - `DELETE /leagues/:leagueID/waiver-claims/:claimID`
/// - `PUT /leagues/:leagueID/waiver-claims/order`
struct WaiverController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let league = routes.grouped("leagues", ":leagueID")
        league.get("waivers", use: waivers)

        let claims = league.grouped("waiver-claims")
        claims.get(use: list)
        claims.post(use: submit)
        claims.put("order", use: reorder)
        claims.delete(":claimID", use: cancel)
    }

    @Sendable
    func waivers(req: Request) async throws -> WaiversResponse {
        try await req.application.rosters.waivers(leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(), on: req.db)
    }

    @Sendable
    func list(req: Request) async throws -> [WaiverClaimResponse] {
        try await req.application.rosters.myClaims(leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(), on: req.db)
    }

    @Sendable
    func submit(req: Request) async throws -> Response {
        let claim = try await req.application.rosters.submitClaim(
            req.content.decode(AddPlayerRequest.self), leagueID: LeagueController.leagueID(req),
            userID: req.authenticatedUserID(), on: req.db
        )
        return try await claim.encodeResponse(status: .created, for: req)
    }

    @Sendable
    func reorder(req: Request) async throws -> [WaiverClaimResponse] {
        try await req.application.rosters.reorderClaims(
            req.content.decode(ClaimOrderRequest.self), leagueID: LeagueController.leagueID(req),
            userID: req.authenticatedUserID(), on: req.db
        )
    }

    @Sendable
    func cancel(req: Request) async throws -> HTTPStatus {
        guard let claimID = req.parameters.get("claimID", as: UUID.self) else {
            throw APIError(status: .notFound, reason: "Claim not found.")
        }
        try await req.application.rosters.cancelClaim(claimID, leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(), on: req.db)
        return .noContent
    }
}
