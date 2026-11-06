import FantasyCore
import Fluent
import Vapor

/// Players with projections under one league's settings (RULES.md §5.3).
/// Members only. Projections are calculated per request from the stored
/// season averages and schedule; nothing per-league is stored.
///
/// - `GET /leagues/:leagueID/players` — filter, search, and page the player pool
/// - `GET /leagues/:leagueID/players/:playerID` — one player with their game log
struct PlayerController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let players = routes.grouped("leagues", ":leagueID", "players")
        players.get(use: list)
        players.get(":playerID", use: show)
    }

    /// Query parameters for `list`. All optional.
    struct ListQuery: Content {
        /// Players who can play this position: `G` includes PG and SG listings,
        /// and `PG` includes G listings (RULES.md §2).
        var position: Position?
        var school: UUID?
        /// `false` hides eliminated players; `true` shows only them.
        var eliminated: Bool?
        /// `true` shows only players not on a team in this league; `false`
        /// shows only players who are.
        var available: Bool?
        /// Case-insensitive match on the player's or school's name.
        var search: String?
        var limit: Int?
        var offset: Int?
    }

    @Sendable
    func list(req: Request) async throws -> PlayerListResponse {
        let settings = try await Self.memberSettings(req)
        let query = try req.query.decode(ListQuery.self)
        let data = try await TournamentData.load(on: req.db)
        let pool = data.pool
        let owned: Set<UUID> = query.available == nil ? [] : Set(
            try await RosterEntryRecord.query(on: req.db)
                .filter(\.$league.$id == LeagueController.leagueID(req))
                .all()
                .map(\.playerID)
        )
        let search = query.search?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""

        let matches = data.players.filter { player in
            guard let school = pool.ncaaTeams[player.ncaaTeamID] else { return false }
            if let position = query.position, !player.position.canFill(position) { return false }
            if let id = query.school, school.id != id { return false }
            if let eliminated = query.eliminated, school.isEliminated != eliminated { return false }
            if let available = query.available, owned.contains(player.id) == available { return false }
            if !search.isEmpty, !player.name.lowercased().contains(search), !school.name.lowercased().contains(search) {
                return false
            }
            return true
        }

        let summaries = Self.summaries(for: matches, data: data, settings: settings)
            .sorted { ($0.projectedTournamentPoints, $1.name) > ($1.projectedTournamentPoints, $0.name) }

        let limit = min(max(query.limit ?? PlayerListResponse.defaultLimit, 1), PlayerListResponse.maximumLimit)
        let offset = max(query.offset ?? 0, 0)
        return PlayerListResponse(total: summaries.count, players: Array(summaries.dropFirst(offset).prefix(limit)))
    }

    @Sendable
    func show(req: Request) async throws -> PlayerDetailResponse {
        let settings = try await Self.memberSettings(req)
        let data = try await TournamentData.load(on: req.db)
        guard let playerID = req.parameters.get("playerID", as: UUID.self),
              let player = data.players.first(where: { $0.id == playerID }),
              let school = data.pool.ncaaTeams[player.ncaaTeamID],
              let summary = Self.summaries(for: [player], data: data, settings: settings).first
        else {
            throw Abort(.notFound, reason: "Player not found.")
        }

        let statsByGame = Dictionary(
            data.stats.filter { $0.playerID == playerID }.map { ($0.gameID, $0.stats) },
            uniquingKeysWith: { first, _ in first }
        )
        let gameLog = data.games
            .filter { $0.involves(school.id) }
            .sorted { $0.tipOff < $1.tipOff }
            .compactMap { game -> GameLogEntry? in
                let opponentID = game.firstTeamID == school.id ? game.secondTeamID : game.firstTeamID
                guard let opponent = data.pool.ncaaTeams[opponentID] else { return nil }
                let stats = statsByGame[game.id]
                // First Four games show their box score but earn no points
                // when First Four scoring is off (RULES.md §9).
                let points = stats.flatMap { line in
                    settings.countsForScoring(game.round) ? settings.points(for: line, seed: school.seed) : nil
                }
                return GameLogEntry(
                    gameID: game.id, round: game.round, tipOff: game.tipOff, status: game.status,
                    opponent: opponent.response, stats: stats, fantasyPoints: points
                )
            }
        return PlayerDetailResponse(player: summary, gameLog: gameLog)
    }

    // MARK: - Helpers

    /// The league's settings, if the user is a member (404 otherwise).
    private static func memberSettings(_ req: Request) async throws -> LeagueSettings {
        let league = try await LeagueController.loadLeague(
            LeagueController.leagueID(req), forMember: req.authenticatedUserID(), on: req.db
        )
        return league.settings
    }

    private static func summaries(for players: [Player], data: TournamentData, settings: LeagueSettings) -> [PlayerSummary] {
        let pool = data.pool
        let tournamentPoints = settings.projectedRemainingPoints(for: players, pool: pool, schedule: data.schedule)
        return players.compactMap { player in
            guard let school = pool.ncaaTeams[player.ncaaTeamID] else { return nil }
            return PlayerSummary(
                id: player.id,
                name: player.name,
                position: player.position,
                school: school.response,
                seasonAverages: player.seasonAverages,
                projectedPointsPerGame: settings.projectedPoints(for: player.seasonAverages, seed: school.seed),
                projectedTournamentPoints: tournamentPoints[player.id] ?? 0
            )
        }
    }
}
