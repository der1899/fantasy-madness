import FantasyCore
import Fluent
import Vapor

/// `GET /leagues/:leagueID/games/:gameID` — one bracket game's box scores
/// under the league's scoring, with the fantasy team each player counts for.
/// Members only.
struct GameController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.grouped("leagues", ":leagueID", "games", ":gameID").get(use: show)
    }

    @Sendable
    func show(req: Request) async throws -> GameDetailResponse {
        let league = try await LeagueRosters.load(leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(), on: req.db)
        let data = league.data
        guard let gameID = req.parameters.get("gameID", as: UUID.self),
              let game = data.games.first(where: { $0.id == gameID })
        else {
            throw APIError(status: .notFound, reason: "Game not found.")
        }
        let schools = Dictionary(uniqueKeysWithValues: data.teams.map { ($0.id, $0.response) })
        guard let bracketGame = BracketGame(game, schools: schools, points: BracketGame.teamPoints(stats: data.stats, players: data.players))
        else {
            throw APIError(status: .notFound, reason: "Game not found.")
        }

        let snapshots = try await LineupSnapshotRecord.query(on: req.db)
            .filter(\.$league.$id == league.leagueID)
            .filter(\.$gameID == gameID)
            .all()
            .map(\.snapshot)
        let lineups = Self.fantasyLineups(game: game, snapshots: snapshots, rosters: league.rosters)
        let stats = Dictionary(data.stats.filter { $0.gameID == gameID }.map { ($0.playerID, $0.stats) }, uniquingKeysWith: { first, _ in first })
        let settings = league.settings

        let teams = bracketGame.teams.map { side in
            let lines = data.players.filter { $0.ncaaTeamID == side.school.id }.map { player in
                let line = stats[player.id]
                let lineup = lineups[player.id]
                return GamePlayerLine(
                    player: PlayerReference(id: player.id, name: player.name), position: player.position, stats: line,
                    fantasyPoints: line.flatMap { settings.countsForScoring(game.round) ? settings.points(for: $0, seed: side.school.seed) : nil },
                    fantasyTeamID: lineup?.teamID, isStarter: lineup?.isStarter
                )
            }
            .sorted { ($0.fantasyPoints ?? -.greatestFiniteMagnitude, $1.player.name) > ($1.fantasyPoints ?? -.greatestFiniteMagnitude, $0.player.name) }
            return GameBoxScoreTeam(school: side.school, players: lines)
        }
        return GameDetailResponse(game: bracketGame, teams: teams)
    }

    /// Player → the fantasy team he counts for in `game` and whether he
    /// started: from the tip-off snapshots once it has started (RULES.md
    /// §5.4), otherwise from the rosters as they are now.
    static func fantasyLineups(game: Game, snapshots: [LineupSnapshot], rosters: [UUID: Roster]) -> [UUID: (teamID: UUID, isStarter: Bool)] {
        var lineups: [UUID: (teamID: UUID, isStarter: Bool)] = [:]
        if game.status == .scheduled {
            for (teamID, roster) in rosters {
                for entry in roster.entries { lineups[entry.playerID] = (teamID, entry.slot.isStarter) }
            }
        } else {
            for snapshot in snapshots where snapshot.gameID == game.id {
                lineups[snapshot.playerID] = (snapshot.fantasyTeamID, snapshot.isStarter)
            }
        }
        return lineups
    }
}
