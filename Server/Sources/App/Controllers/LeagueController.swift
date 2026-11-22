import FantasyCore
import Fluent
import Vapor

/// League setup routes. All require a logged-in user, and all but `create` and
/// `list` require a team in the league. Joining is by invite code
/// (`InviteController`).
///
/// - `POST /leagues` — create a league; the creator is commissioner and gets a team
/// - `GET /leagues` — leagues the user has a team in
/// - `GET /leagues/:leagueID`
/// - `PATCH /leagues/:leagueID/settings` — commissioner only, before the draft
/// - `POST /leagues/:leagueID/cpu-teams` — commissioner only; fills open spots
/// - `POST /leagues/:leagueID/invite-code` — commissioner only; replaces the code
struct LeagueController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let leagues = routes.grouped("leagues")
        leagues.post(use: create)
        leagues.get(use: list)

        let league = leagues.grouped(":leagueID")
        league.get(use: show)
        league.patch("settings", use: updateSettings)
        league.post("cpu-teams", use: fillWithCPUTeams)
        league.post("invite-code", use: replaceInviteCode)
    }

    @Sendable
    func create(req: Request) async throws -> Response {
        let userID = try req.authenticatedUserID()
        let body = try req.content.decode(CreateLeagueRequest.self)
        let name = try Self.validatedName(body.name, label: "League name")
        let teamName = try Self.validatedName(body.teamName, label: "Team name")
        let settings = body.settings ?? .defaults(teamCount: 10)
        try Self.validate(settings)

        let leagueID = try await req.db.serializedTransaction(gate: req.application.transactionGate) { db in
            let league = League(name: name, commissionerID: userID, settings: settings)
            league.inviteCode = try await Self.unusedInviteCode(on: db)
            try await league.save(on: db)
            let team = LeagueTeam(leagueID: try league.requireID(), name: teamName, ownerID: userID, joinOrder: 1)
            try await team.save(on: db)
            return try league.requireID()
        }
        return try await Self.loadLeague(leagueID, on: req.db).response(for: userID)
            .encodeResponse(status: .created, for: req)
    }

    @Sendable
    func list(req: Request) async throws -> [LeagueResponse] {
        let userID = try req.authenticatedUserID()
        let leagueIDs = try await LeagueTeam.query(on: req.db)
            .filter(\.$owner.$id == userID)
            .all()
            .map(\.$league.id)
        guard !leagueIDs.isEmpty else { return [] }

        return try await League.query(on: req.db)
            .filter(\.$id ~~ leagueIDs)
            .with(\.$teams)
            .sort(\.$name)
            .all()
            .map { try $0.response(for: userID) }
    }

    @Sendable
    func show(req: Request) async throws -> LeagueResponse {
        let userID = try req.authenticatedUserID()
        return try await Self.loadLeague(Self.leagueID(req), forMember: userID, on: req.db).response(for: userID)
    }

    /// Commissioner only, while the league is in setup (RULES.md §1). The new
    /// team count can't be below the number of teams already in the league.
    @Sendable
    func updateSettings(req: Request) async throws -> LeagueResponse {
        let userID = try req.authenticatedUserID()
        let leagueID = try Self.leagueID(req)
        let settings = try req.content.decode(UpdateSettingsRequest.self).settings
        try Self.validate(settings)

        try await req.db.serializedTransaction(gate: req.application.transactionGate) { db in
            let league = try await Self.loadLeague(leagueID, forMember: userID, on: db)
            try Self.requireCommissioner(league, userID: userID)
            try Self.requireSetup(league)
            guard settings.teamCount >= league.teams.count else {
                throw APIError(
                    status: .badRequest,
                    reason: "This league already has \(league.teams.count) teams, so the team count can't be lower than that.",
                    code: APIErrorCode.invalidSettings
                )
            }
            league.settings = settings
            try await league.save(on: db)
        }
        return try await Self.loadLeague(leagueID, on: req.db).response(for: userID)
    }

    /// Adds CPU teams until the league is full (RULES.md §10). Does nothing if
    /// it's already full.
    @Sendable
    func fillWithCPUTeams(req: Request) async throws -> LeagueResponse {
        let userID = try req.authenticatedUserID()
        let leagueID = try Self.leagueID(req)

        try await req.db.serializedTransaction(gate: req.application.transactionGate) { db in
            let league = try await Self.loadLeague(leagueID, forMember: userID, on: db)
            try Self.requireCommissioner(league, userID: userID)
            try Self.requireSetup(league)

            var joinOrder = Self.nextJoinOrder(league)
            var cpuNumber = league.teams.count(where: { $0.$owner.id == nil }) + 1
            for _ in league.teams.count..<league.settings.teamCount {
                let team = LeagueTeam(leagueID: leagueID, name: "CPU \(cpuNumber)", ownerID: nil, joinOrder: joinOrder)
                try await team.save(on: db)
                joinOrder += 1
                cpuNumber += 1
            }
        }
        return try await Self.loadLeague(leagueID, on: req.db).response(for: userID)
    }

    /// Gives the league a new invite code. The old one stops working.
    @Sendable
    func replaceInviteCode(req: Request) async throws -> LeagueResponse {
        let userID = try req.authenticatedUserID()
        let leagueID = try Self.leagueID(req)

        try await req.db.serializedTransaction(gate: req.application.transactionGate) { db in
            let league = try await Self.loadLeague(leagueID, forMember: userID, on: db)
            try Self.requireCommissioner(league, userID: userID)
            league.inviteCode = try await Self.unusedInviteCode(on: db)
            try await league.save(on: db)
        }
        return try await Self.loadLeague(leagueID, on: req.db).response(for: userID)
    }

    // MARK: - Helpers

    static func leagueID(_ req: Request) throws -> UUID {
        guard let id = req.parameters.get("leagueID", as: UUID.self) else {
            throw APIError(status: .notFound, reason: "League not found.")
        }
        return id
    }

    /// The league with its teams loaded, or 404.
    static func loadLeague(_ id: UUID, on db: any Database) async throws -> League {
        guard let league = try await League.query(on: db).filter(\.$id == id).with(\.$teams).first() else {
            throw APIError(status: .notFound, reason: "League not found.")
        }
        return league
    }

    /// The league if `userID` has a team in it. Non-members get the same 404 as
    /// a league that doesn't exist, so league IDs can't be probed.
    static func loadLeague(_ id: UUID, forMember userID: UUID, on db: any Database) async throws -> League {
        let league = try await loadLeague(id, on: db)
        guard league.teams.contains(where: { $0.$owner.id == userID }) else {
            throw APIError(status: .notFound, reason: "League not found.")
        }
        return league
    }

    static func validate(_ settings: LeagueSettings) throws {
        let errors = settings.validationErrors()
        guard errors.isEmpty else { throw APIError.invalidSettings(errors) }
    }

    static func validatedName(_ name: String, label: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CreateLeagueRequest.nameLengthRange.contains(trimmed.count) else {
            throw APIError(status: .badRequest, reason: "\(label) must be 1–50 characters.")
        }
        return trimmed
    }

    static func requireCommissioner(_ league: League, userID: UUID) throws {
        guard league.$commissioner.id == userID else {
            throw APIError(status: .forbidden, reason: "Only the commissioner can do that.")
        }
    }

    /// Settings lock and joining closes once the draft starts (RULES.md §1).
    static func requireSetup(_ league: League) throws {
        guard league.status == .setup else {
            throw APIError(status: .conflict, reason: "This league's draft has already started.")
        }
    }

    static func nextJoinOrder(_ league: League) -> Int {
        (league.teams.map(\.joinOrder).max() ?? 0) + 1
    }

    /// A code no other league uses. Checked before saving rather than retried
    /// after a failed insert, which would abort the transaction on Postgres.
    static func unusedInviteCode(on db: any Database) async throws -> String {
        for _ in 0..<5 {
            let code = League.newInviteCode()
            if try await League.query(on: db).filter(\.$inviteCode == code).first() == nil {
                return code
            }
        }
        throw APIError(status: .internalServerError, reason: "Couldn't create an invite code. Please try again.")
    }
}
