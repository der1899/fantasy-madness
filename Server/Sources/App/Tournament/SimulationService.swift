import FantasyCore
import Fluent
import Vapor

/// Runs the simulated tournament (docs/System_Architecture.md §4.1).
///
/// Holds the `MockTournament` in memory and writes everything it produces to
/// the database, which is what the rest of the server reads. Advancing the
/// simulation, and rebuilding it after a restart from the saved seed and
/// event count, come in slice 3f.
actor SimulationService {
    private(set) var tournament: MockTournament?

    /// Loads a new mock tournament, replacing any existing one.
    ///
    /// Leagues that have started drafting depend on the old players, so this
    /// is refused unless `force` is set. With `force`, those leagues go back
    /// to setup.
    func start(seed: UInt64, force: Bool, on db: any Database, logger: Logger) async throws -> TournamentData {
        let mock = MockTournament(seed: seed)

        try await db.transaction { db in
            let started = try await League.query(on: db).filter(\.$status != .setup).all()
            if !started.isEmpty {
                guard force else {
                    throw APIError(
                        status: .conflict,
                        reason: "\(started.count) league(s) have already started drafting. Send \"force\": true to reset them to setup and load a new tournament.",
                        code: APIErrorCode.leaguesInProgress
                    )
                }
                try await Self.resetToSetup(started, on: db)
                logger.notice("Simulation restart reset \(started.count) league(s) to setup.")
                // WEBSOCKETS: push `leagueReset` to each reset league's channel.
            }

            try await PlayerGameStatsRecord.query(on: db).delete()
            try await GameRecord.query(on: db).delete()
            try await PlayerRecord.query(on: db).delete()
            try await NCAATeamRecord.query(on: db).delete()
            try await TournamentStateRecord.query(on: db).delete()

            try await TournamentStateRecord(seed: seed).create(on: db)
            try await mock.ncaaTeams.map(NCAATeamRecord.init).create(on: db)
            try await mock.players.map(PlayerRecord.init).create(on: db)
            try await mock.games.map(GameRecord.init).create(on: db)
        }

        tournament = mock
        logger.info("Loaded simulated tournament with seed \(seed).")
        return try await TournamentData.load(on: db)
    }

    /// Puts leagues back to setup: clears draft picks, rosters, waiver claims,
    /// transactions, and draft order.
    private static func resetToSetup(_ leagues: [League], on db: any Database) async throws {
        for league in leagues {
            league.status = .setup
            league.pickDeadline = nil
            league.lastWaiverRunAt = nil
            try await league.save(on: db)
        }
        let leagueIDs = try leagues.map { try $0.requireID() }
        try await DraftPickRecord.query(on: db).filter(\.$league.$id ~~ leagueIDs).delete()
        try await RosterEntryRecord.query(on: db).filter(\.$league.$id ~~ leagueIDs).delete()
        try await WaiverClaimRecord.query(on: db).filter(\.$league.$id ~~ leagueIDs).delete()
        try await TransactionRecord.query(on: db).filter(\.$league.$id ~~ leagueIDs).delete()
        try await LeagueTeam.query(on: db)
            .filter(\.$league.$id ~~ leagueIDs)
            .set(\.$draftPosition, to: nil)
            .update()
    }
}

extension Application {
    private struct SimulationServiceKey: StorageKey {
        typealias Value = SimulationService
    }

    private struct SimulationModeKey: StorageKey {
        typealias Value = Bool
    }

    private struct TournamentClockKey: StorageKey {
        typealias Value = any TournamentClock
    }

    /// Tournament time: decides player locks and drop waits (RULES.md §6, §7).
    /// Real time for now; slice 3f switches it to a `SimulatedClock` in
    /// simulation mode. Tests set it directly.
    var tournamentClock: any TournamentClock {
        get { storage[TournamentClockKey.self] ?? WallClock() }
        set { storage[TournamentClockKey.self] = newValue }
    }

    var simulation: SimulationService {
        if let existing = storage[SimulationServiceKey.self] { return existing }
        let service = SimulationService()
        storage[SimulationServiceKey.self] = service
        return service
    }

    /// Whether `/admin/sim` routes are available. Any logged-in user can use
    /// them for now (docs/Future_Ideas.md: real admin accounts).
    var isSimulationMode: Bool {
        get { storage[SimulationModeKey.self] ?? false }
        set { storage[SimulationModeKey.self] = newValue }
    }
}
