import Vapor

func routes(_ app: Application) throws {
    app.get("health") { _ in "ok" }

    try app.register(collection: AuthController())

    // Everything below needs `Authorization: Bearer <token>`.
    let authenticated = app.grouped(UserToken.authenticator(), UserToken.guardMiddleware())
    try authenticated.register(collection: LeagueController())
    try authenticated.register(collection: InviteController())
    try authenticated.register(collection: PlayerController())
    try authenticated.register(collection: DraftController())
    try authenticated.register(collection: TeamController())
    try authenticated.register(collection: WaiverController())
    try authenticated.register(collection: StandingsController())
    try authenticated.register(collection: GameController())
    try authenticated.register(collection: LiveController())
    try authenticated.register(collection: TournamentController(simulationMode: app.isSimulationMode))
}
