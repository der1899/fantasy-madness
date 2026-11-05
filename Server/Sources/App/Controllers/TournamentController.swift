import FantasyCore
import Fluent
import Vapor

/// - `GET /tournament` — status of the loaded tournament
/// - `GET /tournament/bracket` — games by round with teams, scores, and winners
/// - `POST /admin/sim/start` — load a mock tournament (simulation mode only)
struct TournamentController: RouteCollection {
    let simulationMode: Bool

    func boot(routes: any RoutesBuilder) throws {
        let tournament = routes.grouped("tournament")
        tournament.get(use: show)
        tournament.get("bracket", use: bracket)

        if simulationMode {
            routes.grouped("admin", "sim").post("start", use: startSimulation)
        }
    }

    @Sendable
    func show(req: Request) async throws -> TournamentResponse {
        try await TournamentData.load(on: req.db).response()
    }

    @Sendable
    func bracket(req: Request) async throws -> BracketResponse {
        let data = try await TournamentData.load(on: req.db)
        let schools = Dictionary(uniqueKeysWithValues: data.teams.map { ($0.id, $0) })
        let schoolOfPlayer = Dictionary(uniqueKeysWithValues: data.players.map { ($0.id, $0.ncaaTeamID) })

        // Team score = the team's box score points added up.
        var points: [UUID: [UUID: Int]] = [:]  // game → school → points
        for line in data.stats {
            guard let school = schoolOfPlayer[line.playerID] else { continue }
            points[line.gameID, default: [:]][school, default: 0] += line.stats.points
        }

        let rounds = TournamentRound.allCases.compactMap { round -> BracketResponse.Round? in
            let games = data.games.filter { $0.round == round }.sorted { $0.tipOff < $1.tipOff }
            guard !games.isEmpty else { return nil }
            return BracketResponse.Round(round: round, games: games.compactMap { game in
                guard let first = schools[game.firstTeamID], let second = schools[game.secondTeamID] else { return nil }
                let started = game.status != .scheduled
                return BracketGame(
                    id: game.id,
                    round: game.round,
                    tipOff: game.tipOff,
                    status: game.status,
                    teams: [first, second].map { school in
                        BracketTeam(school: school.response, score: started ? points[game.id]?[school.id] ?? 0 : nil)
                    },
                    winnerID: game.winnerID
                )
            })
        }
        return BracketResponse(rounds: rounds)
    }

    @Sendable
    func startSimulation(req: Request) async throws -> Response {
        let body = try req.content.decode(StartSimulationRequest.self)
        let seed = body.seed ?? UInt64.random(in: 0...UInt64.max)
        let data = try await req.application.simulation.start(
            seed: seed, force: body.force ?? false, on: req.db, logger: req.logger
        )
        return try await data.response().encodeResponse(status: .created, for: req)
    }
}
