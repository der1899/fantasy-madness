import FantasyCore
import Fluent
import Logging
import Synchronization
import Testing
import VaporTesting
@testable import App

/// Runs `test` against a fully configured app with a fresh in-memory database.
func withTestApp(_ test: (Application) async throws -> Void) async throws {
    try await withApp(configure: { try await configure($0) }, test)
}

extension Application {
    /// Signs up a user and returns their token and profile.
    func signup(_ username: String, password: String = "password123") async throws -> AuthResponse {
        var result: AuthResponse?
        try await testing().test(.POST, "auth/signup", beforeRequest: { req in
            try req.content.encode(SignupRequest(username: username, password: password))
        }, afterResponse: { res in
            #expect(res.status == .created)
            result = try res.content.decode(AuthResponse.self)
        })
        return try #require(result)
    }

    /// Creates a league as `auth`'s user and returns it.
    func createLeague(
        as auth: AuthResponse,
        name: String = "Test League",
        settings: LeagueSettings? = nil
    ) async throws -> LeagueResponse {
        var result: LeagueResponse?
        try await testing().test(.POST, "leagues", beforeRequest: { req in
            req.authorize(auth)
            try req.content.encode(CreateLeagueRequest(name: name, teamName: "\(auth.user.username)'s team", settings: settings))
        }, afterResponse: { res in
            #expect(res.status == .created)
            result = try res.content.decode(LeagueResponse.self)
        })
        return try #require(result)
    }

    /// Joins `league` through its invite code and returns the updated league.
    @discardableResult
    func join(_ league: LeagueResponse, as auth: AuthResponse, teamName: String? = nil) async throws -> LeagueResponse {
        let code = try #require(league.inviteCode, "Pass the league as the commissioner sees it.")
        var result: LeagueResponse?
        try await testing().test(.POST, "invites/\(code)/join", beforeRequest: { req in
            req.authorize(auth)
            try req.content.encode(JoinLeagueRequest(teamName: teamName ?? "\(auth.user.username)'s team"))
        }, afterResponse: { res in
            #expect(res.status == .ok)
            result = try res.content.decode(LeagueResponse.self)
        })
        return try #require(result)
    }

    /// Sends everything the app logs to `logs` from now on.
    func captureLogs(into logs: CapturedLogs) {
        logger = Logger(label: "test") { _ in CapturingLogHandler(logs: logs) }
    }
}

extension Application {
    /// Loads a mock tournament through the admin route.
    @discardableResult
    func startSimulation(as auth: AuthResponse, seed: UInt64 = 7, force: Bool? = nil) async throws -> TournamentResponse {
        var result: TournamentResponse?
        try await testing().test(.POST, "admin/sim/start", beforeRequest: { req in
            req.authorize(auth)
            try req.content.encode(StartSimulationRequest(seed: seed, force: force))
        }, afterResponse: { res in
            #expect(res.status == .created)
            result = try res.content.decode(TournamentResponse.self)
        })
        return try #require(result)
    }

    /// Plays the tournament's first game (a First Four game) with the same
    /// seed and writes the result to the database, the way the game loop will
    /// in slice 3f. Returns the finished game.
    @discardableResult
    func playFirstGame(seed: UInt64 = 7) async throws -> Game {
        var mock = MockTournament(seed: seed)
        var finished: Game?
        while finished == nil, let event = mock.advanceToNextEvent() {
            if case .final(let game) = event { finished = game }
        }
        let game = try #require(finished)

        let record = try #require(try await GameRecord.find(game.id, on: db))
        record.update(from: game)
        try await record.save(on: db)
        try await mock.stats.filter { $0.gameID == game.id }.map(PlayerGameStatsRecord.init).create(on: db)
        for team in mock.ncaaTeams where team.isEliminated {
            let teamRecord = try #require(try await NCAATeamRecord.find(team.id, on: db))
            teamRecord.isEliminated = true
            try await teamRecord.save(on: db)
        }
        return game
    }
}

/// Moves a league past setup directly in the database. Starting the draft
/// through the API comes in slice 3d.
func setStatus(_ status: LeagueStatus, league id: UUID, on db: any Database) async throws {
    let league = try #require(try await League.find(id, on: db))
    league.status = status
    try await league.save(on: db)
}

extension TestingHTTPRequest {
    mutating func authorize(_ auth: AuthResponse) {
        headers.bearerAuthorization = BearerAuthorization(token: auth.token)
    }
}

/// Log lines captured during a test, with their metadata.
final class CapturedLogs: Sendable {
    struct Entry: Sendable {
        var level: Logger.Level
        var message: String
        var metadata: Logger.Metadata
    }

    private let storage = Mutex<[Entry]>([])

    var entries: [Entry] { storage.withLock { $0 } }

    func append(_ entry: Entry) {
        storage.withLock { $0.append(entry) }
    }
}

struct CapturingLogHandler: LogHandler {
    let logs: CapturedLogs
    var metadata: Logger.Metadata = [:]
    var logLevel: Logger.Level = .trace
    var metadataProvider: Logger.MetadataProvider?

    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { metadata[key] }
        set { metadata[key] = newValue }
    }

    func log(event: LogEvent) {
        let combined = metadata.merging(event.metadata ?? [:]) { _, new in new }
        logs.append(.init(level: event.level, message: "\(event.message)", metadata: combined))
    }
}
