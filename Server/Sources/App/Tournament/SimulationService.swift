import FantasyCore
import Fluent
import Synchronization
import Vapor

/// Runs the simulated tournament: the game loop (docs/System_Architecture.md §4.1).
///
/// Holds the `MockTournament` in memory and plays it forward to the simulated
/// clock, writing everything to the database, which is what the rest of the
/// server reads. In time order it:
/// - saves each tip-off and final (status, box scores, eliminations),
/// - records lineup snapshots at each tip-off (RULES.md §5.4),
/// - runs unlock processing for each league when a round unlocks: CPU drops
///   and claims, the claims batch, then CPU lineups (RULES.md §6, §7, §10),
/// - marks leagues complete after the championship.
///
/// Each step pushes live updates after it's saved (docs/System_Architecture.md
/// §4.4). Jumping time ahead sends every update along the way, in order.
///
/// After a restart, `restore` rebuilds the tournament from the saved seed and
/// event count: the mock always plays out the same way from the same seed.
///
/// LIVE DATA: real tournaments need a live stats source driving this same loop
/// (docs/Future_Ideas.md). Until then the loop runs only in simulation mode.
actor SimulationService {
    let clock: SimulatedClock
    private let events: EventHub
    private(set) var tournament: MockTournament?
    /// Set while the loop is playing events, so overlapping calls (the
    /// once-a-second tick and an admin request) don't interleave.
    private var isRunning = false

    private let gate: TransactionGate

    init(clock: SimulatedClock, events: EventHub, gate: TransactionGate) {
        self.clock = clock
        self.events = events
        self.gate = gate
    }

    // MARK: - Loading

    /// Loads a new mock tournament, replacing any existing one, with the clock
    /// paused an hour before the first tip-off.
    ///
    /// Leagues that have started drafting depend on the old players, so this
    /// is refused unless `force` is set. With `force`, those leagues go back
    /// to setup.
    func start(seed: UInt64, force: Bool, on db: any Database, logger: Logger) async throws -> TournamentData {
        let mock = MockTournament(seed: seed)
        let startTime = (mock.firstTipOff ?? Date()).addingTimeInterval(-3600)

        let resetLeagues: [UUID] = try await db.serializedTransaction(gate: gate) { db in
            let started = try await League.query(on: db).filter(\.$status != .setup).all()
            if !started.isEmpty {
                guard force else {
                    // The app asks to confirm, then resends with `force`.
                    let reason = started.count == 1
                        ? "A league has already started drafting. Loading a new tournament will send it back to setup."
                        : "\(started.count) leagues have already started drafting. Loading a new tournament will send them back to setup."
                    throw APIError(
                        status: .conflict,
                        reason: reason,
                        code: APIErrorCode.leaguesInProgress
                    )
                }
                try await Self.resetToSetup(started, on: db)
                logger.notice("Simulation restart reset \(started.count) league(s) to setup.")
            }

            try await PlayerGameStatsRecord.query(on: db).delete()
            try await GameRecord.query(on: db).delete()
            try await PlayerRecord.query(on: db).delete()
            try await NCAATeamRecord.query(on: db).delete()
            try await TournamentStateRecord.query(on: db).delete()

            let state = TournamentStateRecord(seed: seed)
            state.simTime = startTime
            try await state.create(on: db)
            try await mock.ncaaTeams.map(NCAATeamRecord.init).create(on: db)
            try await mock.players.map(PlayerRecord.init).create(on: db)
            try await mock.games.map(GameRecord.init).create(on: db)
            return try started.map { try $0.requireID() }
        }
        for leagueID in resetLeagues {
            await events.publish(.leagueReset, to: .league(leagueID))
        }

        tournament = mock
        clock.reset(to: startTime, speed: 0)
        logger.info("Loaded simulated tournament with seed \(seed).")
        return try await TournamentData.load(on: db)
    }

    /// Rebuilds the simulation after a restart from the saved seed and event
    /// count. The clock comes back paused at the saved time.
    func restore(on db: any Database, logger: Logger) async throws {
        guard let state = try await TournamentStateRecord.query(on: db).first(),
              let seed = state.seed.flatMap(UInt64.init)
        else { return }

        var mock = MockTournament(seed: seed)
        for _ in 0..<state.eventsPlayed {
            _ = mock.advanceToNextEvent()
        }
        tournament = mock
        clock.reset(to: state.simTime ?? (mock.firstTipOff ?? Date()).addingTimeInterval(-3600), speed: 0)
        logger.info("Restored simulated tournament with seed \(seed) after \(state.eventsPlayed) events.")
    }

    // MARK: - Controls

    func status(on db: any Database) async throws -> SimulationStatusResponse {
        let mock = try requireTournament()
        let state = try await TournamentStateRecord.query(on: db).first()
        return SimulationStatusResponse(
            seed: state?.seed.flatMap(UInt64.init),
            simulatedTime: clock.now,
            speed: clock.speed,
            eventsPlayed: state?.eventsPlayed ?? 0,
            currentRound: Self.currentRound(mock),
            nextEventAt: mock.nextEventDate,
            isComplete: mock.isComplete
        )
    }

    func setSpeed(_ speed: Double, on db: any Database) async throws -> SimulationStatusResponse {
        _ = try requireTournament()
        clock.setSpeed(speed)
        try await saveTime(on: db)
        return try await status(on: db)
    }

    /// Jumps tournament time forward. Everything in between happens in order,
    /// exactly as if the clock had run (RULES.md §6, §7, §10).
    func advance(_ request: AdvanceSimulationRequest, rosters: RosterService, on db: any Database, logger: Logger) async throws -> SimulationStatusResponse {
        guard !isRunning else {
            throw APIError(status: .conflict, reason: "The simulation is already advancing. Try again in a moment.")
        }
        isRunning = true
        defer { isRunning = false }
        var mock = try requireTournament()

        switch request.mode {
        case .nextEvent:
            if let next = mock.nextEventDate {
                try await catchUp(to: next, mock: &mock, rosters: rosters, on: db, logger: logger)
            }
        case .hours:
            guard let hours = request.hours, hours > 0 else {
                throw APIError(status: .badRequest, reason: "Choose a number of hours greater than zero.")
            }
            try await catchUp(to: clock.now.addingTimeInterval(hours * 3600), mock: &mock, rosters: rosters, on: db, logger: logger)
        case .endOfRound:
            guard let round = Self.currentRound(mock) else { break }
            while Self.currentRound(mock) == round, let next = mock.nextEventDate {
                try await catchUp(to: next, mock: &mock, rosters: rosters, on: db, logger: logger)
            }
            // The round is over; wait out the longest unlock delay so every
            // league's unlock processing runs.
            if let unlock = try await Self.latestUnlock(of: round, in: mock, on: db) {
                try await catchUp(to: unlock, mock: &mock, rosters: rosters, on: db, logger: logger)
            }
        case .endOfTournament:
            while let next = mock.nextEventDate {
                try await catchUp(to: next, mock: &mock, rosters: rosters, on: db, logger: logger)
            }
        }
        return try await status(on: db)
    }

    /// Called once a second while the server runs: follows the clock when
    /// it's running.
    func tick(rosters: RosterService, on db: any Database, logger: Logger) async throws {
        guard !isRunning, clock.speed > 0, var mock = tournament else { return }
        isRunning = true
        defer { isRunning = false }
        try await catchUp(to: clock.now, mock: &mock, rosters: rosters, on: db, logger: logger)
    }

    /// Replaces a box score (RULES.md §5.4). Points are always computed from
    /// raw stats, so every score updates. Pushes `statCorrected` to the
    /// tournament, and `standingsChanged` to leagues that had the player in a
    /// lineup for that game.
    func correctStats(_ request: StatCorrectionRequest, on db: any Database) async throws {
        var mock = try requireTournament()
        guard let record = try await PlayerGameStatsRecord.query(on: db)
            .filter(\.$playerID == request.playerID)
            .filter(\.$gameID == request.gameID)
            .first()
        else {
            throw APIError(status: .notFound, reason: "That player has no box score for that game.")
        }
        record.stats = request.stats
        try await record.save(on: db)
        mock.correctStats(PlayerGameStats(playerID: request.playerID, gameID: request.gameID, stats: request.stats))
        tournament = mock

        await events.publish(.statCorrected(playerID: request.playerID, gameID: request.gameID), to: .tournament)
        let leagueIDs = Set(try await LineupSnapshotRecord.query(on: db)
            .filter(\.$playerID == request.playerID)
            .filter(\.$gameID == request.gameID)
            .all()
            .map(\.$league.id))
        for leagueID in leagueIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            await events.publish(.standingsChanged, to: .league(leagueID))
        }
    }

    // MARK: - The loop

    /// Plays events and unlock processing in time order, up to `time`.
    /// Unlocks go before an event at the same moment, so lineups are set
    /// before the next tip-off.
    private func catchUp(to time: Date, mock: inout MockTournament, rosters: RosterService, on db: any Database, logger: Logger) async throws {
        while true {
            let nextEvent = mock.nextEventDate.flatMap { $0 <= time ? $0 : nil }
            let nextUnlock = try await Self.nextPendingUnlock(in: mock, on: db).flatMap { $0.time <= time ? $0 : nil }

            // The clock moves to each step's time before it's saved and
            // announced. Locks and claim waits are judged against the clock,
            // and apps reload as soon as they hear about a step, so a step
            // announced before its time would still show players unlocked
            // (found by the web client's tests, W11).
            if let unlock = nextUnlock, nextEvent.map({ unlock.time <= $0 }) ?? true {
                clock.advance(to: unlock.time)
                try await processUnlock(unlock, rosters: rosters, on: db, logger: logger)
            } else if let eventDate = nextEvent, let event = mock.advanceToNextEvent() {
                tournament = mock
                clock.advance(to: eventDate)
                let leagueIDs = try await save(event, mock: mock, on: db)
                await publish(event, mock: mock, leagueIDs: leagueIDs)
            } else {
                break
            }
        }
        clock.advance(to: time)
        try await saveTime(on: db)
    }

    /// Saves one tip-off or final. After a final, returns the leagues whose
    /// standings changed.
    private func save(_ event: SimulationEvent, mock: MockTournament, on db: any Database) async throws -> [UUID] {
        try await db.serializedTransaction(gate: gate) { db in
            let game = event.game
            guard let record = try await GameRecord.find(game.id, on: db) else { return [] }
            var leagueIDs: [UUID] = []

            switch event {
            case .tipOff:
                record.update(from: game)
                try await record.save(on: db)
                try await Self.recordSnapshots(for: game, mock: mock, on: db)

            case .final:
                record.update(from: game)
                try await record.save(on: db)
                try await mock.stats.filter { $0.gameID == game.id }.map(PlayerGameStatsRecord.init).create(on: db)
                if let loser = game.loserID {
                    try await NCAATeamRecord.query(on: db).filter(\.$id == loser).set(\.$isEliminated, to: true).update()
                }
                // Before the championship marks them complete.
                leagueIDs = try await League.query(on: db).filter(\.$status ~~ [.drafting, .active]).all().map { try $0.requireID() }
                if game.round == .championship {
                    try await League.query(on: db).filter(\.$status ~~ [.drafting, .active]).set(\.$status, to: .complete).update()
                }
            }

            // The mock creates later-round games as winners advance; save any
            // that are new.
            let saved = Set(try await GameRecord.query(on: db).all().compactMap(\.id))
            for newGame in mock.games where !saved.contains(newGame.id) {
                try await GameRecord(newGame).create(on: db)
            }
            if let state = try await TournamentStateRecord.query(on: db).first() {
                state.eventsPlayed += 1
                state.simTime = event.date
                try await state.save(on: db)
            }
            return leagueIDs
        }
    }

    /// Pushes a saved tip-off (players lock) or final. A final sends the
    /// game, the eliminated school, then `standingsChanged` to `leagueIDs`.
    /// After the championship, that last `standingsChanged` is how leagues
    /// hear they're complete (docs/Future_Ideas.md: `leagueComplete`).
    private func publish(_ event: SimulationEvent, mock: MockTournament, leagueIDs: [UUID]) async {
        let game = event.game
        switch event {
        case .tipOff:
            await events.publish(.gameStarted(gameID: game.id, round: game.round, schoolIDs: [game.firstTeamID, game.secondTeamID]), to: .tournament)
        case .final:
            let eliminated = Set(mock.games.filter { $0.status == .final }.compactMap(\.loserID))
            var schools: [UUID: SchoolResponse] = [:]
            for team in mock.ncaaTeams where game.involves(team.id) {
                var school = team.response
                school.isEliminated = eliminated.contains(team.id)
                schools[team.id] = school
            }
            let points = BracketGame.teamPoints(stats: mock.stats.filter { $0.gameID == game.id }, players: mock.players)
            if let bracketGame = BracketGame(game, schools: schools, points: points) {
                await events.publish(.gameFinal(bracketGame), to: .tournament)
            }
            if let loser = game.loserID.flatMap({ schools[$0] }) {
                await events.publish(.teamEliminated(loser), to: .tournament)
            }
            for leagueID in leagueIDs {
                await events.publish(.standingsChanged, to: .league(leagueID))
            }
        }
    }

    /// Where every rostered player in this game sits at tip-off, for every
    /// league that's drafting or active. Drafting leagues count too: players
    /// drafted before a game score in it (RULES.md §4).
    private static func recordSnapshots(for game: Game, mock: MockTournament, on db: any Database) async throws {
        let playerIDs = mock.players.filter { game.involves($0.ncaaTeamID) }.map(\.id)
        let leagueIDs = try await League.query(on: db).filter(\.$status ~~ [.drafting, .active]).all().map { try $0.requireID() }
        guard !playerIDs.isEmpty, !leagueIDs.isEmpty else { return }

        let entries = try await RosterEntryRecord.query(on: db)
            .filter(\.$league.$id ~~ leagueIDs)
            .filter(\.$playerID ~~ playerIDs)
            .all()
        for entry in entries {
            let snapshot = LineupSnapshot(fantasyTeamID: entry.$team.id, playerID: entry.playerID, gameID: game.id, isStarter: entry.starterIndex != nil)
            try await LineupSnapshotRecord(leagueID: entry.$league.id, snapshot: snapshot).create(on: db)
        }
    }

    private struct PendingUnlock {
        let leagueID: UUID
        let round: TournamentRound
        let time: Date
    }

    /// The earliest round that has unlocked (or will, at its unlock time) but
    /// hasn't been processed for an active league. Not the championship:
    /// nothing follows it.
    private static func nextPendingUnlock(in mock: MockTournament, on db: any Database) async throws -> PendingUnlock? {
        let leagues = try await League.query(on: db).filter(\.$status == .active).all()
        guard !leagues.isEmpty else { return nil }
        let schedule = mock.schedule
        let leagueIDs = try leagues.map { try $0.requireID() }
        let processed = Set(try await RoundUnlockRecord.query(on: db).filter(\.$league.$id ~~ leagueIDs).all().map {
            "\($0.$league.id)-\($0.round.rawValue)"
        })

        var earliest: PendingUnlock?
        for league in leagues {
            let id = try league.requireID()
            for round in TournamentRound.allCases where round != .championship && !processed.contains("\(id)-\(round.rawValue)") {
                guard let time = schedule.unlockTime(for: round, settings: league.settings) else { continue }
                if earliest.map({ time < $0.time }) ?? true {
                    earliest = PendingUnlock(leagueID: id, round: round, time: time)
                }
            }
        }
        return earliest
    }

    /// RULES.md §10 order: CPU drops and claims, the claims batch, CPU lineups.
    private func processUnlock(_ unlock: PendingUnlock, rosters: RosterService, on db: any Database, logger: Logger) async throws {
        try await rosters.cpuDropsAndClaims(leagueID: unlock.leagueID, now: unlock.time, on: db)
        try await rosters.runBatch(leagueID: unlock.leagueID, now: unlock.time, on: db)
        try await rosters.cpuLineups(leagueID: unlock.leagueID, now: unlock.time, on: db)
        try await RoundUnlockRecord(leagueID: unlock.leagueID, round: unlock.round, at: unlock.time).create(on: db)
        logger.info("Processed \(unlock.round.rawValue) unlock for league \(unlock.leagueID).")
        await events.publish(.lineupsUnlocked(unlock.round), to: .league(unlock.leagueID))
    }

    /// When `round` unlocks in the active league with the longest delay.
    private static func latestUnlock(of round: TournamentRound, in mock: MockTournament, on db: any Database) async throws -> Date? {
        let leagues = try await League.query(on: db).filter(\.$status == .active).all()
        let schedule = mock.schedule
        let times = leagues.compactMap { schedule.unlockTime(for: round, settings: $0.settings) }
        return times.max() ?? mock.games.filter { $0.round == round }.compactMap(\.endedAt).max()
    }

    // MARK: - Helpers

    private func requireTournament() throws -> MockTournament {
        guard let tournament else {
            throw APIError(status: .notFound, reason: "No tournament has been loaded yet.", code: APIErrorCode.noTournament)
        }
        return tournament
    }

    private func saveTime(on db: any Database) async throws {
        guard let state = try await TournamentStateRecord.query(on: db).first() else { return }
        state.simTime = clock.now
        try await state.save(on: db)
    }

    private static func currentRound(_ mock: MockTournament) -> TournamentRound? {
        mock.games.filter { $0.status != .final }.map(\.round).min()
    }

    /// Puts leagues back to setup: clears draft picks, rosters, waiver claims,
    /// transactions, snapshots, processed unlocks, and draft order.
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
        try await LineupSnapshotRecord.query(on: db).filter(\.$league.$id ~~ leagueIDs).delete()
        try await RoundUnlockRecord.query(on: db).filter(\.$league.$id ~~ leagueIDs).delete()
        try await LeagueTeam.query(on: db)
            .filter(\.$league.$id ~~ leagueIDs)
            .set(\.$draftPosition, to: nil)
            .update()
    }
}

extension Game {
    /// The school that lost, once the game has a winner.
    var loserID: UUID? {
        guard let winnerID else { return nil }
        return winnerID == firstTeamID ? secondTeamID : firstTeamID
    }
}

extension SimulationEvent {
    var date: Date {
        switch self {
        case .tipOff(let game): game.tipOff
        case .final(let game): game.endedAt ?? game.tipOff
        }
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
    /// The simulation's clock in simulation mode, real time otherwise. Tests
    /// can set it directly.
    var tournamentClock: any TournamentClock {
        get { storage[TournamentClockKey.self] ?? WallClock() }
        set { storage[TournamentClockKey.self] = newValue }
    }

    var simulation: SimulationService {
        get {
            if let existing = storage[SimulationServiceKey.self] { return existing }
            let service = SimulationService(clock: SimulatedClock(start: Date(), speed: 0), events: events, gate: transactionGate)
            storage[SimulationServiceKey.self] = service
            return service
        }
        set { storage[SimulationServiceKey.self] = newValue }
    }

    /// Whether `/admin/sim` routes are available. Any logged-in user can use
    /// them for now (docs/Future_Ideas.md: real admin accounts).
    var isSimulationMode: Bool {
        get { storage[SimulationModeKey.self] ?? false }
        set { storage[SimulationModeKey.self] = newValue }
    }
}

/// Follows the simulated clock once a second while the server runs.
final class SimulationTicker: LifecycleHandler {
    private let task = Mutex<Task<Void, Never>?>(nil)

    func didBootAsync(_ application: Application) async throws {
        let ticker = Task { [weak application] in
            while true {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard !Task.isCancelled, let app = application else { return }
                do {
                    try await app.simulation.tick(rosters: app.rosters, on: app.db, logger: app.logger)
                } catch {
                    app.logger.error("Simulation tick failed: \(error)")
                }
            }
        }
        task.withLock { $0 = ticker }
    }

    /// Stops and waits, so a tick never runs after the database shuts down.
    func shutdownAsync(_ application: Application) async {
        let running = task.withLock { current -> Task<Void, Never>? in
            defer { current = nil }
            return current
        }
        running?.cancel()
        await running?.value
    }
}
