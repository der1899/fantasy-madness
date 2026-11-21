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
        /// Only players with a place on this team's roster (RULES.md §4), as
        /// the draft allows. The response lists the positions still open.
        var fitsTeam: UUID?
        var limit: Int?
        var offset: Int?
    }

    @Sendable
    func list(req: Request) async throws -> PlayerListResponse {
        let league = try await LeagueRosters.load(leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(), on: req.db)
        let query = try req.query.decode(ListQuery.self)
        let data = league.data
        let pool = data.pool
        let owned = Set(league.owners.keys)
        let search = query.search?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let fitsRoster = try query.fitsTeam.map { teamID in
            guard let roster = league.rosters[teamID] else { throw APIError(status: .notFound, reason: "Team not found.") }
            return roster
        }

        let matches = data.players.filter { player in
            guard let school = pool.ncaaTeams[player.ncaaTeamID] else { return false }
            if let position = query.position, !player.position.canFill(position) { return false }
            if let id = query.school, school.id != id { return false }
            if let eliminated = query.eliminated, school.isEliminated != eliminated { return false }
            if let available = query.available, owned.contains(player.id) == available { return false }
            if let fitsRoster, !league.settings.canPlace(player, in: fitsRoster) { return false }
            if !search.isEmpty, !player.name.lowercased().contains(search), !school.name.lowercased().contains(search) {
                return false
            }
            return true
        }

        let summaries = league.summaries(for: matches, at: req.application.tournamentClock.now)
            .sorted { ($0.projectedTournamentPoints, $1.name) > ($1.projectedTournamentPoints, $0.name) }

        let limit = min(max(query.limit ?? PlayerListResponse.defaultLimit, 1), PlayerListResponse.maximumLimit)
        let offset = max(query.offset ?? 0, 0)
        return PlayerListResponse(total: summaries.count, players: Array(summaries.dropFirst(offset).prefix(limit)),
                                  openPositions: fitsRoster.flatMap { league.settings.openPositions(in: $0) })
    }

    @Sendable
    func show(req: Request) async throws -> PlayerDetailResponse {
        let league = try await LeagueRosters.load(leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(), on: req.db)
        let settings = league.settings
        let data = league.data
        guard let playerID = req.parameters.get("playerID", as: UUID.self),
              let player = data.players.first(where: { $0.id == playerID }),
              let school = data.pool.ncaaTeams[player.ncaaTeamID],
              let summary = league.summaries(for: [player], at: req.application.tournamentClock.now).first
        else {
            throw APIError(status: .notFound, reason: "Player not found.")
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
        let snapshots = try await LeagueStandings.snapshots(for: league, on: req.db)
        return PlayerDetailResponse(player: summary, gameLog: gameLog,
                                    pointsByTeam: try LeagueStandings.pointsByTeam(for: playerID, in: league, snapshots: snapshots))
    }
}
