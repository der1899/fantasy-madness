import FantasyCore
import Vapor

/// WEBSOCKETS: (kept on purpose) actions return the whole draft room, which
/// helps on first load and after a reconnect, alongside the live updates.
/// Re-evaluate later (docs/Future_Ideas.md: polling safety nets).
///
/// Draft routes (RULES.md §4). Members only; each returns the draft room after
/// the action, including any CPU picks it triggered.
///
/// - `POST /leagues/:leagueID/draft/start` — commissioner only
/// - `GET /leagues/:leagueID/draft`
/// - `POST /leagues/:leagueID/draft/picks` — owner of the team on the clock
/// - `POST /leagues/:leagueID/draft/force-autopick` — commissioner only
struct DraftController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let draft = routes.grouped("leagues", ":leagueID", "draft")
        draft.get(use: show)
        draft.post("start", use: start)
        draft.post("picks", use: pick)
        draft.post("force-autopick", use: forceAutoPick)
    }

    @Sendable
    func show(req: Request) async throws -> DraftResponse {
        try await state(req)
    }

    @Sendable
    func start(req: Request) async throws -> DraftResponse {
        try await req.application.drafts.start(
            leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(),
            now: req.application.draftClock.now, on: req.db
        )
        return try await state(req)
    }

    @Sendable
    func pick(req: Request) async throws -> DraftResponse {
        let body = try req.content.decode(MakePickRequest.self)
        try await req.application.drafts.pick(
            playerID: body.playerID, leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(),
            now: req.application.draftClock.now, on: req.db
        )
        return try await state(req)
    }

    @Sendable
    func forceAutoPick(req: Request) async throws -> DraftResponse {
        try await req.application.drafts.forceAutoPick(
            leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(),
            now: req.application.draftClock.now, on: req.db
        )
        return try await state(req)
    }

    private func state(_ req: Request) async throws -> DraftResponse {
        try await req.application.drafts.state(
            leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(),
            now: req.application.draftClock.now, on: req.db
        )
    }
}
