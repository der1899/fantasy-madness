import FantasyCore
import Fluent
import FluentSQLiteDriver
import JWT
import Vapor

/// Sets up the database, login tokens, and routes.
///
/// Environment variables (a `.env` file in the working directory also works):
/// - `JWT_SECRET`: signs login tokens. Required in production.
/// - `DATABASE_PATH`: the SQLite file. Defaults to `fantasy-madness.sqlite`.
/// - `SIMULATION_MODE`: `true` enables `/admin/sim` routes. Always on in tests
///   unless `simulationMode` says otherwise.
/// - `WEB_ROOT`: the built web app to serve. Defaults to `../Web/dist` when
///   it exists; without one, only the API is served.
///
/// Tests use an in-memory database unless they pass `databasePath`, and serve
/// a web app only when they pass `webRoot`.
public func configure(
    _ app: Application, simulationMode: Bool? = nil, databasePath: String? = nil, webRoot: String? = nil
) async throws {
    // Made before any request can ask for it, so there's only ever one
    // (docs/System_Architecture.md §5).
    _ = app.transactionGate
    app.isSimulationMode = simulationMode
        ?? (Environment.get("SIMULATION_MODE").map { $0.lowercased() == "true" } ?? (app.environment == .testing))
    if app.isSimulationMode {
        // Tournament time follows the simulation's clock (paused until told otherwise).
        let clock = SimulatedClock(start: Date(), speed: 0)
        app.simulation = SimulationService(clock: clock, events: app.events, gate: app.transactionGate)
        app.tournamentClock = clock
    }
    // LIVE DATA: without simulation mode, tournament time is real time and
    // nothing plays games yet; a live stats source comes later
    // (docs/Future_Ideas.md).

    // Friendly error bodies for users, full details in the log.
    app.middleware = Middlewares()
    app.middleware.use(RouteLoggingMiddleware(logLevel: .info))
    app.middleware.use(APIErrorMiddleware())
    if let root = WebApp.root(for: app, configured: webRoot) {
        WebApp.use(root: root, on: app)
    }

    // SQLite for now; switching to Postgres only changes this block
    // (docs/System_Architecture.md §5).
    if let databasePath {
        app.databases.use(.sqlite(.file(databasePath)), as: .sqlite)
    } else if app.environment == .testing {
        app.databases.use(.sqlite(.memory), as: .sqlite)
    } else {
        let path = Environment.get("DATABASE_PATH") ?? "fantasy-madness.sqlite"
        app.databases.use(.sqlite(.file(path)), as: .sqlite)
    }

    app.migrations.add(CreateUsers())
    app.migrations.add(CreateLeagues())
    app.migrations.add(CreateLeagueTeams())
    app.migrations.add(CreateTournamentTables())
    app.migrations.add(CreateDraftTables())
    app.migrations.add(CreateWaiverTables())
    app.migrations.add(CreateGameLoopTables())
    try await app.autoMigrate()

    try await configureTokens(app)

    if app.environment == .testing {
        // The lowest bcrypt cost keeps tests fast. Never use this outside tests.
        app.passwords.use(.bcrypt(cost: 4))
    }

    // Create shared services up front so concurrent first uses can't make two.
    _ = app.events
    _ = app.drafts
    _ = app.rosters

    try routes(app)

    if app.isSimulationMode {
        try await app.simulation.restore(on: app.db, logger: app.logger)
    }

    // Tests run pick timers and the simulation by hand.
    if app.environment != .testing {
        app.lifecycle.use(DraftTicker())
        if app.isSimulationMode {
            app.lifecycle.use(SimulationTicker())
        }
    }
}

private func configureTokens(_ app: Application) async throws {
    let secret: String
    if let configured = Environment.get("JWT_SECRET"), !configured.isEmpty {
        secret = configured
    } else if app.environment == .production {
        throw Abort(.internalServerError, reason: "JWT_SECRET must be set in production.")
    } else {
        app.logger.warning("JWT_SECRET is not set; using an insecure development secret.")
        secret = "fantasy-madness-development-secret"
    }
    await app.jwt.keys.add(hmac: HMACKey(from: secret), digestAlgorithm: .sha256)
}
