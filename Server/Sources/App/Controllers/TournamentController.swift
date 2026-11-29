import FantasyCore
import Fluent
import Vapor

/// - `GET /tournament` — status of the loaded tournament
/// - `GET /tournament/bracket` — games by round with teams, scores, and winners
/// - `POST /admin/sim/start` — load a mock tournament (simulation mode only)
/// - `GET /admin/sim` — simulated time, speed, and progress
/// - `POST /admin/sim/advance` — jump forward: next event, end of round, hours, or the whole tournament
/// - `POST /admin/sim/speed` — 0 pauses; 60 means one real minute per tournament hour
/// - `POST /admin/sim/stat-correction` — replace a box score
struct TournamentController: RouteCollection {
    /// Random seeds, when the request has none, run from 1 to this.
    static let maximumRandomSeed: UInt64 = 999_999

    let simulationMode: Bool

    func boot(routes: any RoutesBuilder) throws {
        let tournament = routes.grouped("tournament")
        tournament.get(use: show)
        tournament.get("bracket", use: bracket)

        if simulationMode {
            let sim = routes.grouped("admin", "sim")
            sim.post("start", use: startSimulation)
            sim.get(use: simulationStatus)
            sim.post("advance", use: advance)
            sim.post("speed", use: setSpeed)
            sim.post("stat-correction", use: correctStats)
        }
    }

    @Sendable
    func show(req: Request) async throws -> TournamentResponse {
        try await TournamentData.load(on: req.db).response()
    }

    @Sendable
    func bracket(req: Request) async throws -> BracketResponse {
        let data = try await TournamentData.load(on: req.db)
        let schools = Dictionary(uniqueKeysWithValues: data.teams.map { ($0.id, $0.response) })
        let points = BracketGame.teamPoints(stats: data.stats, players: data.players)

        let rounds = TournamentRound.allCases.compactMap { round -> BracketResponse.Round? in
            let games = data.games.filter { $0.round == round }.sorted { $0.tipOff < $1.tipOff }
            guard !games.isEmpty else { return nil }
            return BracketResponse.Round(round: round, games: games.compactMap {
                BracketGame($0, schools: schools, points: points)
            })
        }
        return BracketResponse(rounds: rounds)
    }

    @Sendable
    func simulationStatus(req: Request) async throws -> SimulationStatusResponse {
        try await req.application.simulation.status(on: req.db)
    }

    @Sendable
    func advance(req: Request) async throws -> SimulationStatusResponse {
        try await req.application.simulation.advance(
            req.content.decode(AdvanceSimulationRequest.self), rosters: req.application.rosters, on: req.db, logger: req.logger
        )
    }

    @Sendable
    func setSpeed(req: Request) async throws -> SimulationStatusResponse {
        try await req.application.simulation.setSpeed(req.content.decode(SetSimulationSpeedRequest.self).speed, on: req.db)
    }

    @Sendable
    func correctStats(req: Request) async throws -> HTTPStatus {
        try await req.application.simulation.correctStats(req.content.decode(StatCorrectionRequest.self), on: req.db)
        return .noContent
    }

    @Sendable
    func startSimulation(req: Request) async throws -> Response {
        let body = try req.content.decode(StartSimulationRequest.self)
        // Short enough to read, type back in, and hold exactly in a browser
        // (decided 2026-11-29).
        let seed = body.seed ?? UInt64.random(in: 1...TournamentController.maximumRandomSeed)
        let data = try await req.application.simulation.start(
            seed: seed, force: body.force ?? false, on: req.db, logger: req.logger
        )
        return try await data.response().encodeResponse(status: .created, for: req)
    }
}
