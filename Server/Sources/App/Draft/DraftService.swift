import FantasyCore
import Fluent
import Synchronization
import Vapor

/// Runs league drafts (RULES.md §4).
///
/// Picks are saved as rows; each action rebuilds FantasyCore's `Draft` from
/// them, so the tested rules decide whose turn it is and what's legal. This
/// actor handles every draft change in the server, so a request and the
/// background timer check can't both make the same pick. (With more than one
/// server instance this would need database row locks; one instance is fine.)
actor DraftService {
    private let events: EventHub
    private let gate: TransactionGate

    init(events: EventHub, gate: TransactionGate) {
        self.events = events
        self.gate = gate
    }

    // MARK: - Actions

    /// Commissioner only. Needs a full league, a loaded tournament, and no
    /// scoring game tipped off yet. Randomizes the draft order, then lets CPU
    /// teams pick until a person is on the clock.
    func start(leagueID: UUID, userID: UUID, now: Date, on db: any Database) async throws {
        let outcome = try await db.serializedTransaction(gate: gate) { db in
            let league = try await LeagueController.loadLeague(leagueID, forMember: userID, on: db)
            try LeagueController.requireCommissioner(league, userID: userID)
            try LeagueController.requireSetup(league)
            guard league.teams.count == league.settings.teamCount else {
                throw Self.rejected(
                    "The league has \(league.teams.count) of \(league.settings.teamCount) teams. Fill the open spots with CPU teams or invite more players before drafting.",
                    status: .conflict
                )
            }
            let data = try await TournamentData.load(on: db)
            // RULES.md §4: drafts must start before the first scoring game.
            let started = data.games.contains { league.settings.countsForScoring($0.round) && $0.status != .scheduled }
            guard !started else {
                throw APIError(
                    status: .conflict,
                    reason: "The tournament has already tipped off, so this league can't start a draft.",
                    code: APIErrorCode.tournamentStarted
                )
            }

            var generator = SystemRandomNumberGenerator()
            let ordered = Draft.randomDraftPositions(for: try league.teams.map(Self.fantasyTeam), using: &generator)
            for team in ordered {
                guard let record = league.teams.first(where: { $0.id == team.id }) else { continue }
                record.draftPosition = team.draftPosition
                try await record.save(on: db)
            }
            league.status = .drafting
            try await league.save(on: db)

            var context = try await DraftContext.load(league: league, data: data, on: db)
            let firstPick = context.draft.currentSlot
            try await context.advanceAutomatically(now: now, on: db)
            return (firstPick, context.outcome)
        }
        await events.publish(.draftStarted(firstPick: outcome.0, deadline: nil), to: .league(leagueID))
        await publish(outcome.1, leagueID: leagueID)
    }

    /// The owner of the team on the clock picks a player.
    func pick(playerID: UUID, leagueID: UUID, userID: UUID, now: Date, on db: any Database) async throws {
        let outcome = try await db.serializedTransaction(gate: gate) { db in
            var context = try await DraftContext.load(leagueID: leagueID, userID: userID, on: db)
            guard let slot = context.draft.currentSlot else { throw Self.rejected(DraftError.draftComplete) }
            guard context.league.teams.first(where: { $0.id == slot.teamID })?.$owner.id == userID else {
                throw Self.rejected("It's not your turn to pick.", status: .conflict)
            }
            try await context.makePick(playerID, now: now, on: db)
            try await context.advanceAutomatically(now: now, on: db)
            return context.outcome
        }
        await publish(outcome, leagueID: leagueID)
    }

    /// Commissioner only: auto-picks for whoever is on the clock (RULES.md §4).
    func forceAutoPick(leagueID: UUID, userID: UUID, now: Date, on db: any Database) async throws {
        let outcome = try await db.serializedTransaction(gate: gate) { db in
            var context = try await DraftContext.load(leagueID: leagueID, userID: userID, on: db)
            try LeagueController.requireCommissioner(context.league, userID: userID)
            guard context.draft.currentSlot != nil else { throw Self.rejected(DraftError.draftComplete) }
            try await context.autoPick(now: now, on: db)
            try await context.advanceAutomatically(now: now, on: db)
            return context.outcome
        }
        await publish(outcome, leagueID: leagueID)
    }

    /// Auto-picks for every league whose pick timer has run out. Called every
    /// second by `DraftTicker`, and before showing a draft so it's never stale.
    /// Returns how many picks were made.
    @discardableResult
    func processExpiredPicks(now: Date, leagueID: UUID? = nil, on db: any Database) async throws -> Int {
        var query = League.query(on: db)
            .filter(\.$status == .drafting)
            .filter(\.$pickDeadline <= now)
        if let leagueID { query = query.filter(\.$id == leagueID) }

        var made = 0
        for league in try await query.all() {
            let id = try league.requireID()
            let outcome: DraftOutcome? = try await db.serializedTransaction(gate: gate) { db in
                // Re-read inside the transaction in case a pick just happened.
                let league = try await LeagueController.loadLeague(id, on: db)
                guard league.status == .drafting, let deadline = league.pickDeadline, deadline <= now else { return nil }
                var context = try await DraftContext.load(league: league, data: try await TournamentData.load(on: db), on: db)
                try await context.autoPick(now: now, on: db)
                try await context.advanceAutomatically(now: now, on: db)
                return context.outcome
            }
            if let outcome {
                made += 1
                await publish(outcome, leagueID: id)
            }
        }
        return made
    }

    /// The draft room for a member, after catching up on expired timers.
    func state(leagueID: UUID, userID: UUID, now: Date, on db: any Database) async throws -> DraftResponse {
        _ = try await LeagueController.loadLeague(leagueID, forMember: userID, on: db)
        // WEBSOCKETS: (kept on purpose) a safety net so a fresh load is never
        // stale, even if a live update was missed. Re-evaluate later
        // (docs/Future_Ideas.md: polling safety nets).
        try await processExpiredPicks(now: now, leagueID: leagueID, on: db)
        let league = try await LeagueController.loadLeague(leagueID, on: db)
        guard league.status != .setup else {
            return DraftResponse(
                status: .setup, teams: try league.teams.map { try $0.response() }, rounds: league.settings.rosterSize,
                picks: [], currentPick: nil, pickDeadline: nil, isComplete: false
            )
        }
        return try await DraftContext.load(league: league, data: try await TournamentData.load(on: db), on: db).response()
    }

    // MARK: - Helpers

    /// Pushes the picks an action made, then who's on the clock or that the
    /// draft is over. Called after the transaction commits.
    private func publish(_ outcome: DraftOutcome, leagueID: UUID) async {
        let channel = LiveChannel.league(leagueID)
        await events.publish(outcome.picks.map(LiveEvent.pickMade), to: channel)
        if outcome.isComplete {
            await events.publish(.draftComplete, to: channel)
        } else if let next = outcome.next {
            await events.publish(.onTheClock(next, deadline: outcome.deadline), to: channel)
        }
    }

    static func fantasyTeam(_ team: LeagueTeam) throws -> FantasyTeam {
        FantasyTeam(
            id: try team.requireID(), leagueID: team.$league.id, name: team.name,
            ownerUserID: team.$owner.id, draftPosition: team.draftPosition ?? 0
        )
    }

    static func rejected(_ reason: String, status: HTTPResponseStatus = .conflict) -> APIError {
        APIError(status: status, reason: reason, code: APIErrorCode.draftRejected)
    }

    /// Friendly messages for FantasyCore's draft errors; the raw error is logged.
    static func rejected(_ error: DraftError) -> APIError {
        let reason: String
        var status = HTTPResponseStatus.conflict
        switch error {
        case .draftComplete: reason = "The draft is over."
        case .notOnTheClock: reason = "It's not your turn to pick."
        case .unknownPlayer:
            reason = "Player not found."
            status = .notFound
        case .playerAlreadyDrafted: reason = "That player has already been drafted."
        case .playerEliminated: reason = "That player's team has been eliminated."
        case .noRosterSpot: reason = "Your roster has no open spot that player can fill."
        case .noEligiblePlayer: reason = "No available player fits this roster."
        }
        return APIError(status: status, reason: reason, code: APIErrorCode.draftRejected, logDetails: "DraftError: \(error)")
    }
}

/// A league's draft rebuilt from its saved picks, plus what's needed to save
/// new ones.
private struct DraftContext {
    let league: League
    let leagueID: UUID
    let data: TournamentData
    var draft: Draft
    /// When each saved pick was made, by overall pick number.
    let pickedAt: [Int: Date]
    /// Picks made through this context, for live updates.
    private(set) var newPicks: [DraftPickResponse] = []

    /// What changed, for live updates after the transaction commits.
    var outcome: DraftOutcome {
        DraftOutcome(picks: newPicks, next: draft.currentSlot, deadline: league.pickDeadline, isComplete: draft.isComplete)
    }

    static func load(leagueID: UUID, userID: UUID, on db: any Database) async throws -> DraftContext {
        let league = try await LeagueController.loadLeague(leagueID, forMember: userID, on: db)
        guard league.status == .drafting else {
            throw DraftService.rejected(league.status == .setup ? "The draft hasn't started yet." : "The draft is over.")
        }
        return try await load(league: league, data: try await TournamentData.load(on: db), on: db)
    }

    static func load(league: League, data: TournamentData, on db: any Database) async throws -> DraftContext {
        let leagueID = try league.requireID()
        let records = try await DraftPickRecord.query(on: db)
            .filter(\.$league.$id == leagueID)
            .sort(\.$overall)
            .all()
        let teams = try league.teams.map(DraftService.fantasyTeam)
        let draft = Draft(teams: teams, settings: league.settings, replaying: records.map(\.event), pool: data.pool)
        let pickedAt = Dictionary(records.compactMap { record in record.pickedAt.map { (record.overall, $0) } }, uniquingKeysWith: { first, _ in first })
        return DraftContext(league: league, leagueID: leagueID, data: data, draft: draft, pickedAt: pickedAt)
    }

    /// Validates and saves one pick for the team on the clock.
    mutating func makePick(_ playerID: UUID, isAutoPick: Bool = false, now: Date, on db: any Database) async throws {
        guard let slot = draft.currentSlot else { throw DraftService.rejected(DraftError.draftComplete) }
        do throws(DraftError) {
            try draft.pick(playerID, by: slot.teamID, in: data.pool, isAutoPick: isAutoPick)
        } catch {
            throw DraftService.rejected(error)
        }
        try await DraftPickRecord(leagueID: leagueID, slot: slot, playerID: playerID, isAutoPick: isAutoPick).create(on: db)
        if let entry = draft.rosters[slot.teamID]?.entries.last {
            try await RosterEntryRecord(leagueID: leagueID, teamID: slot.teamID, entry: entry).create(on: db)
        }
        let player = data.pool.players[playerID]
        newPicks.append(DraftPickResponse(
            slot: slot, playerID: playerID, playerName: player?.name, position: player?.position,
            isAutoPick: isAutoPick, pickedAt: now
        ))
    }

    /// The best available player for the team on the clock, or a skip when
    /// nobody fits (RULES.md §4).
    mutating func autoPick(now: Date, on db: any Database) async throws {
        guard let slot = draft.currentSlot else { return }
        if let player = draft.autoPickChoice(in: data.pool, schedule: data.schedule) {
            try await makePick(player.id, isAutoPick: true, now: now, on: db)
        } else {
            draft.skipCurrentPick()
            try await DraftPickRecord(leagueID: leagueID, slot: slot, playerID: nil, isAutoPick: true).create(on: db)
            newPicks.append(DraftPickResponse(slot: slot, playerID: nil, playerName: nil, isAutoPick: true, pickedAt: now))
        }
    }

    /// CPU teams pick until a person is on the clock or the draft ends. Then
    /// sets the next deadline, or finishes the draft.
    mutating func advanceAutomatically(now: Date, on db: any Database) async throws {
        let cpuTeams = Set(league.teams.filter { $0.$owner.id == nil }.compactMap(\.id))
        while let slot = draft.currentSlot, cpuTeams.contains(slot.teamID) {
            try await autoPick(now: now, on: db)
        }

        if draft.isComplete {
            league.status = .active
            league.pickDeadline = nil
        } else {
            league.pickDeadline = league.settings.pickTimer.duration.map { now.addingTimeInterval(TimeInterval($0.components.seconds)) }
        }
        try await league.save(on: db)
    }

    func response() throws -> DraftResponse {
        let players = data.pool.players
        var picks = draft.picks.map { pick in
            DraftPickResponse(
                slot: pick.slot, playerID: pick.playerID, playerName: players[pick.playerID]?.name,
                position: players[pick.playerID]?.position,
                isAutoPick: pick.isAutoPick, pickedAt: pickedAt[pick.slot.overall]
            )
        }
        picks += draft.skippedSlots.map {
            DraftPickResponse(slot: $0, playerID: nil, playerName: nil, isAutoPick: true, pickedAt: pickedAt[$0.overall])
        }
        picks.sort { $0.slot.overall < $1.slot.overall }

        return DraftResponse(
            status: league.status,
            teams: try league.teams.sorted { ($0.draftPosition ?? 0) < ($1.draftPosition ?? 0) }.map { try $0.response() },
            rounds: league.settings.rosterSize,
            picks: picks,
            currentPick: draft.currentSlot,
            pickDeadline: league.pickDeadline,
            isComplete: draft.isComplete
        )
    }
}

/// What a draft action changed, published once its transaction commits.
struct DraftOutcome: Sendable {
    var picks: [DraftPickResponse]
    var next: DraftSlot?
    var deadline: Date?
    var isComplete: Bool
}

// MARK: - App wiring

extension Application {
    private struct DraftServiceKey: StorageKey {
        typealias Value = DraftService
    }

    private struct DraftClockKey: StorageKey {
        typealias Value = any TournamentClock
    }

    var drafts: DraftService {
        if let existing = storage[DraftServiceKey.self] { return existing }
        let service = DraftService(events: events, gate: transactionGate)
        storage[DraftServiceKey.self] = service
        return service
    }

    /// Pick timers run on real time, even in simulation mode. Tests replace
    /// this with a `SimulatedClock`.
    var draftClock: any TournamentClock {
        get { storage[DraftClockKey.self] ?? WallClock() }
        set { storage[DraftClockKey.self] = newValue }
    }
}

/// Checks for expired pick timers once a second while the server runs.
final class DraftTicker: LifecycleHandler {
    private let task = Mutex<Task<Void, Never>?>(nil)

    func didBootAsync(_ application: Application) async throws {
        let ticker = Task { [weak application] in
            while true {
                // Sleep throws once the task is cancelled; stop right away
                // rather than touching a database that's shutting down.
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard !Task.isCancelled, let app = application else { return }
                do {
                    try await app.drafts.processExpiredPicks(now: app.draftClock.now, on: app.db)
                } catch {
                    app.logger.error("Draft timer check failed: \(error)")
                }
            }
        }
        task.withLock { $0 = ticker }
    }

    /// Stops the timer and waits for any check in progress to finish, so it
    /// never runs after the database shuts down.
    func shutdownAsync(_ application: Application) async {
        let running = task.withLock { current -> Task<Void, Never>? in
            defer { current = nil }
            return current
        }
        running?.cancel()
        await running?.value
    }
}
