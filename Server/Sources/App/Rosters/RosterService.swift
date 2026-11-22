import FantasyCore
import Fluent
import Vapor

/// Rosters, lineups, adds, drops, and waiver claims (RULES.md §2, §6, §7).
///
/// Every change is checked with FantasyCore: roster rules, player locks,
/// eliminations, and drop waits. This actor handles every roster change in
/// the server; the database also allows each player on only one team per
/// league, which guards against two adds racing.
///
/// Roster changes are pushed to the league channel after they're saved
/// (docs/System_Architecture.md §4.4).
actor RosterService {
    private let events: EventHub
    private let gate: TransactionGate

    init(events: EventHub, gate: TransactionGate) {
        self.events = events
        self.gate = gate
    }

    // MARK: - Viewing

    /// Any member can view any team in the league.
    func team(_ teamID: UUID, leagueID: UUID, userID: UUID, now: Date, on db: any Database) async throws -> TeamDetailResponse {
        let league = try await LeagueRosters.load(leagueID: leagueID, userID: userID, on: db)
        var detail = try Self.detail(of: teamID, in: league, now: now)
        detail.contributions = LeagueStandings.contributions(
            of: teamID, in: league, snapshots: try await LeagueStandings.snapshots(for: league, on: db)
        )
        return detail
    }

    // MARK: - Lineups, adds, and drops

    /// Moves players between starter slots and the bench. The request must
    /// list exactly the players on the roster.
    func setLineup(_ request: LineupRequest, teamID: UUID, leagueID: UUID, userID: UUID, now: Date, on db: any Database) async throws -> TeamDetailResponse {
        try await db.serializedTransaction(gate: gate) { db in
            var league = try await LeagueRosters.load(leagueID: leagueID, userID: userID, on: db)
            _ = try league.ownedTeam(teamID, by: userID)
            try Self.requireActive(league.league)

            let current = league.rosters[teamID] ?? Roster(teamID: teamID)
            let proposed = Roster(teamID: teamID, entries: request.entries.map {
                RosterEntry(playerID: $0.playerID, slot: $0.starterIndex.map(RosterSlot.starter) ?? .bench)
            })
            guard Set(proposed.entries.map(\.playerID)) == Set(current.entries.map(\.playerID)) else {
                throw Self.rejected("A lineup must include exactly the players on your roster. Use add and drop to change who's on it.", status: .badRequest)
            }
            let rosterErrors = league.settings.validationErrors(for: proposed, players: league.data.pool.players)
            guard rosterErrors.isEmpty else {
                throw APIError(
                    status: .badRequest, reason: "That lineup isn't allowed.", code: APIErrorCode.rosterRejected,
                    details: rosterErrors.map(\.message), logDetails: "RosterError: \(rosterErrors)"
                )
            }
            try Self.requireUnlocked(from: current, to: proposed, in: league, now: now)
            try await league.save([teamID: proposed], on: db)
        }
        await publishRosterChanges([teamID], leagueID: leagueID)
        return try await team(teamID, leagueID: leagueID, userID: userID, now: now, on: db)
    }

    /// Drops a player who isn't locked (RULES.md §6, §8). He starts his drop
    /// wait (§7).
    func drop(_ playerID: UUID, teamID: UUID, leagueID: UUID, userID: UUID, now: Date, on db: any Database) async throws -> TeamDetailResponse {
        try await db.serializedTransaction(gate: gate) { db in
            var league = try await LeagueRosters.load(leagueID: leagueID, userID: userID, on: db)
            _ = try league.ownedTeam(teamID, by: userID)
            try Self.requireActive(league.league)

            var roster = league.rosters[teamID] ?? Roster(teamID: teamID)
            guard roster.entries.contains(where: { $0.playerID == playerID }) else {
                throw Self.rejected("That player isn't on your roster.", status: .notFound)
            }
            let before = roster
            roster.entries.removeAll { $0.playerID == playerID }
            try Self.requireUnlocked(from: before, to: roster, in: league, now: now)

            try await league.save([teamID: roster], on: db)
            try await TransactionRecord(leagueID: leagueID, teamID: teamID, kind: .drop, playerID: playerID, viaClaim: false, at: now).create(on: db)
        }
        await publishRosterChanges([teamID], leagueID: leagueID)
        return try await team(teamID, leagueID: leagueID, userID: userID, now: now, on: db)
    }

    /// An instant pickup, optionally dropping someone (RULES.md §7). Not for
    /// players who are locked, eliminated, owned, or in a drop wait.
    func add(_ request: AddPlayerRequest, teamID: UUID, leagueID: UUID, userID: UUID, now: Date, on db: any Database) async throws -> TeamDetailResponse {
        try await db.serializedTransaction(gate: gate) { db in
            var league = try await LeagueRosters.load(leagueID: leagueID, userID: userID, on: db)
            _ = try league.ownedTeam(teamID, by: userID)
            try Self.requireActive(league.league)
            let player = try league.player(request.playerID)

            if league.isClaimOnly(player.id, at: now) {
                throw APIError(
                    status: .conflict,
                    reason: "\(player.name) was recently dropped, so he can only be added with a waiver claim for now.",
                    code: APIErrorCode.claimOnly
                )
            }

            var rosters = league.rosters
            let before = rosters[teamID] ?? Roster(teamID: teamID)
            // Locks come first: they're the reason users most need to see.
            var touched = [player.id]
            if let drop = request.dropPlayerID { touched.append(drop) }
            try Self.requireUnlocked(touched, in: league, now: now)
            do throws(WaiverFailure) {
                try Waivers.add(player.id, dropping: request.dropPlayerID, to: teamID, rosters: &rosters, pool: league.data.pool, settings: league.settings)
            } catch {
                throw Self.rejected(error)
            }
            let after = rosters[teamID] ?? Roster(teamID: teamID)
            try Self.requireUnlocked(from: before, to: after, in: league, now: now)

            try await league.save([teamID: after], on: db)
            if let dropped = request.dropPlayerID {
                try await TransactionRecord(leagueID: leagueID, teamID: teamID, kind: .drop, playerID: dropped, viaClaim: false, at: now).create(on: db)
            }
            try await TransactionRecord(leagueID: leagueID, teamID: teamID, kind: .add, playerID: player.id, viaClaim: false, at: now).create(on: db)
        }
        await publishRosterChanges([teamID], leagueID: leagueID)
        return try await team(teamID, leagueID: leagueID, userID: userID, now: now, on: db)
    }

    // MARK: - Waiver claims

    /// The user's team in the league: claims are always for your own team.
    private static func ownTeam(in league: LeagueRosters, userID: UUID) throws -> UUID {
        guard let id = league.league.teams.first(where: { $0.$owner.id == userID })?.id else {
            throw APIError(status: .forbidden, reason: "You don't have a team in this league.")
        }
        return id
    }

    func submitClaim(_ request: AddPlayerRequest, leagueID: UUID, userID: UUID, on db: any Database) async throws -> WaiverClaimResponse {
        try await db.serializedTransaction(gate: gate) { db in
            let league = try await LeagueRosters.load(leagueID: leagueID, userID: userID, on: db)
            let teamID = try Self.ownTeam(in: league, userID: userID)
            try Self.requireActive(league.league)
            let player = try league.player(request.playerID)

            let pending = try await WaiverClaimRecord.query(on: db)
                .filter(\.$team.$id == teamID).filter(\.$status == .pending).count()
            guard pending < LeagueSettings.maxPendingClaims else {
                throw Self.rejected("You can have at most \(LeagueSettings.maxPendingClaims) pending claims. Cancel one to add another.")
            }
            let owners = league.owners
            guard owners[player.id] != teamID else { throw Self.rejected("\(player.name) is already on your roster.") }
            guard !league.data.pool.isEliminated(player) else { throw Self.rejected(WaiverFailure.playerEliminated) }
            if let drop = request.dropPlayerID, owners[drop] != teamID {
                throw Self.rejected(WaiverFailure.dropPlayerNotOnRoster)
            }

            let claim = WaiverClaimRecord(leagueID: leagueID, teamID: teamID, addPlayerID: player.id, dropPlayerID: request.dropPlayerID)
            try await claim.create(on: db)
            return try claim.response(names: Self.names(league))
        }
    }

    func cancelClaim(_ claimID: UUID, leagueID: UUID, userID: UUID, on db: any Database) async throws {
        let league = try await LeagueRosters.load(leagueID: leagueID, userID: userID, on: db)
        let teamID = try Self.ownTeam(in: league, userID: userID)
        guard let claim = try await WaiverClaimRecord.find(claimID, on: db), claim.$team.id == teamID else {
            throw APIError(status: .notFound, reason: "Claim not found.")
        }
        guard claim.status == .pending else { throw Self.rejected("That claim has already been decided.") }
        try await claim.delete(on: db)
    }

    /// Ranks all of the team's pending claims, best first.
    func reorderClaims(_ request: ClaimOrderRequest, leagueID: UUID, userID: UUID, on db: any Database) async throws -> [WaiverClaimResponse] {
        try await db.serializedTransaction(gate: gate) { db in
            let league = try await LeagueRosters.load(leagueID: leagueID, userID: userID, on: db)
            let teamID = try Self.ownTeam(in: league, userID: userID)
            let pending = try await Self.pendingClaims(teamID: teamID, on: db)
            guard request.claimIDs.count == pending.count, Set(request.claimIDs) == Set(pending.compactMap(\.id)) else {
                throw Self.rejected("Send every one of your pending claims, each once, in the order you want.", status: .badRequest)
            }
            let byID = Dictionary(uniqueKeysWithValues: pending.compactMap { claim in claim.id.map { ($0, claim) } })
            for (index, id) in request.claimIDs.enumerated() {
                guard let claim = byID[id] else { continue }
                claim.rank = index + 1
                try await claim.save(on: db)
            }
            return try Self.sortedPending(pending).map { try $0.response(names: Self.names(league)) }
        }
    }

    func myClaims(leagueID: UUID, userID: UUID, on db: any Database) async throws -> [WaiverClaimResponse] {
        let league = try await LeagueRosters.load(leagueID: leagueID, userID: userID, on: db)
        let teamID = try Self.ownTeam(in: league, userID: userID)
        let names = Self.names(league)
        return try Self.sortedPending(try await Self.pendingClaims(teamID: teamID, on: db)).map { try $0.response(names: names) }
    }

    /// The waiver order, the user's pending claims, and the last batch's
    /// results (visible to everyone, RULES.md §7).
    func waivers(leagueID: UUID, userID: UUID, on db: any Database) async throws -> WaiversResponse {
        let league = try await LeagueRosters.load(leagueID: leagueID, userID: userID, on: db)
        let names = Self.names(league)
        let order = try await Self.waiverOrder(league, on: db)
        let mine = league.league.teams.first(where: { $0.$owner.id == userID }).flatMap(\.id)

        var lastResults: [WaiverClaimResponse] = []
        if let lastRun = league.league.lastWaiverRunAt {
            lastResults = try await WaiverClaimRecord.query(on: db)
                .filter(\.$league.$id == leagueID)
                // Only the latest batch has times at or after the last run.
                .filter(\.$processedAt >= lastRun)
                .all()
                .map { try $0.response(names: names) }
        }
        var myClaims: [WaiverClaimRecord] = []
        if let mine {
            myClaims = try Self.sortedPending(try await Self.pendingClaims(teamID: mine, on: db))
        }
        let teams = Dictionary(uniqueKeysWithValues: try league.league.teams.map { (try $0.requireID(), $0) })
        return WaiversResponse(
            order: try order.compactMap { try teams[$0]?.response() },
            lastRunAt: league.league.lastWaiverRunAt,
            myClaims: try myClaims.map { try $0.response(names: names) },
            lastResults: lastResults
        )
    }

    // MARK: - The claims batch

    /// Runs the claims batch for a league (RULES.md §7). The game loop calls
    /// this when a round unlocks. Returns every decided claim, and pushes
    /// `waiversProcessed` then `rosterChanged` for each team that changed.
    @discardableResult
    func runBatch(leagueID: UUID, now: Date, on db: any Database) async throws -> [WaiverClaimResponse] {
        let batch: (claims: [WaiverClaimResponse], changed: [UUID])? = try await db.serializedTransaction(gate: gate) { db in
            var league = try await LeagueRosters.load(league: LeagueController.loadLeague(leagueID, on: db), on: db)
            guard league.league.status == .active else { return nil }

            let records = try await WaiverClaimRecord.query(on: db)
                .filter(\.$league.$id == leagueID).filter(\.$status == .pending).all()
            let claims = try records.map { try $0.claim() }
            let order = try await Self.waiverOrder(league, on: db)
            let result = Waivers.process(claims: claims, order: order, rosters: league.rosters, pool: league.data.pool, settings: league.settings)

            let changed = result.rosters.filter { league.rosters[$0.key] != $0.value }
            try await league.save(changed, on: db)

            for record in records {
                guard let id = record.id, let outcome = result.outcomes[id] else { continue }
                record.processedAt = now
                switch outcome {
                case .awarded:
                    record.status = .awarded
                    if let dropped = record.dropPlayerID {
                        try await TransactionRecord(leagueID: leagueID, teamID: record.$team.id, kind: .drop, playerID: dropped, viaClaim: true, at: now).create(on: db)
                    }
                    try await TransactionRecord(leagueID: leagueID, teamID: record.$team.id, kind: .add, playerID: record.addPlayerID, viaClaim: true, at: now).create(on: db)
                case .failed(let failure):
                    record.status = .failed
                    record.failureReason = failure.message
                }
                try await record.save(on: db)
            }

            league.league.lastWaiverRunAt = now
            try await league.league.save(on: db)

            let names = Self.names(league)
            return (try records.map { try $0.response(names: names) }, Array(changed.keys))
        }
        guard let batch else { return [] }
        await events.publish(.waiversProcessed(
            awarded: batch.claims.count(where: { $0.status == .awarded }),
            failed: batch.claims.count(where: { $0.status == .failed })
        ), to: .league(leagueID))
        await publishRosterChanges(batch.changed, leagueID: leagueID)
        return batch.claims
    }

    // MARK: - CPU teams at unlock time

    /// CPU teams drop eliminated players who aren't locked, then submit
    /// ranked claims for their open spots (RULES.md §10). Run before the
    /// claims batch. Replaces any earlier pending CPU claims.
    func cpuDropsAndClaims(leagueID: UUID, now: Date, on db: any Database) async throws {
        let changedTeams: [UUID] = try await db.serializedTransaction(gate: gate) { db in
            var league = try await LeagueRosters.load(league: LeagueController.loadLeague(leagueID, on: db), on: db)
            guard league.league.status == .active else { return [] }
            let cpuTeams = try league.league.teams.filter { $0.$owner.id == nil }.map { try $0.requireID() }
            let pool = league.data.pool
            let schedule = league.data.schedule

            var changed: [UUID: Roster] = [:]
            for teamID in cpuTeams {
                let roster = league.rosters[teamID] ?? Roster(teamID: teamID)
                let kept = league.settings.cpuDropEliminated(from: roster, pool: pool, schedule: schedule, at: now)
                guard kept != roster else { continue }
                changed[teamID] = kept
                let keptIDs = Set(kept.entries.map(\.playerID))
                for entry in roster.entries where !keptIDs.contains(entry.playerID) {
                    try await TransactionRecord(leagueID: leagueID, teamID: teamID, kind: .drop, playerID: entry.playerID, viaClaim: false, at: now).create(on: db)
                }
            }
            try await league.save(changed, on: db)

            try await WaiverClaimRecord.query(on: db)
                .filter(\.$team.$id ~~ cpuTeams).filter(\.$status == .pending).delete()
            let owned = Set(league.owners.keys)
            let available = league.data.players.filter { !owned.contains($0.id) }
            for teamID in cpuTeams {
                let roster = league.rosters[teamID] ?? Roster(teamID: teamID)
                let claims = league.settings.cpuClaims(for: roster, available: available, pool: pool, schedule: schedule, submittedAt: now)
                for claim in claims.prefix(LeagueSettings.maxPendingClaims) {
                    let record = WaiverClaimRecord(leagueID: leagueID, teamID: teamID, addPlayerID: claim.addPlayerID, dropPlayerID: nil)
                    record.rank = claim.rank
                    try await record.create(on: db)
                }
            }
            return Array(changed.keys)
        }
        await publishRosterChanges(changedTeams, leagueID: leagueID)
    }

    /// CPU teams set their best lineup (RULES.md §10). Run after the batch.
    func cpuLineups(leagueID: UUID, now: Date, on db: any Database) async throws {
        let changedTeams: [UUID] = try await db.serializedTransaction(gate: gate) { db in
            var league = try await LeagueRosters.load(league: LeagueController.loadLeague(leagueID, on: db), on: db)
            guard league.league.status == .active else { return [] }
            var changed: [UUID: Roster] = [:]
            for team in league.league.teams where team.$owner.id == nil {
                let teamID = try team.requireID()
                let roster = league.rosters[teamID] ?? Roster(teamID: teamID)
                let lineup = league.settings.cpuLineup(for: roster, pool: league.data.pool, schedule: league.data.schedule, at: now)
                if lineup != roster { changed[teamID] = lineup }
            }
            try await league.save(changed, on: db)
            return Array(changed.keys)
        }
        await publishRosterChanges(changedTeams, leagueID: leagueID)
    }

    // MARK: - Helpers

    /// `rosterChanged` for each team, in a stable order. Call after the change
    /// is saved, so the app's refetch sees it.
    private func publishRosterChanges(_ teamIDs: [UUID], leagueID: UUID) async {
        await events.publish(teamIDs.sorted { $0.uuidString < $1.uuidString }.map { .rosterChanged(teamID: $0) }, to: .league(leagueID))
    }

    private static func detail(of teamID: UUID, in league: LeagueRosters, now: Date) throws -> TeamDetailResponse {
        let team = try league.team(teamID)
        let roster = league.rosters[teamID] ?? Roster(teamID: teamID)
        let players = roster.entries.compactMap { league.data.pool.players[$0.playerID] }
        let summaries = Dictionary(uniqueKeysWithValues: league.summaries(for: players, at: now).map { ($0.id, $0) })

        let rosterPlayers = roster.entries.compactMap { entry -> RosterPlayer? in
            guard let summary = summaries[entry.playerID] else { return nil }
            var starterIndex: Int?
            if case .starter(let index) = entry.slot { starterIndex = index }
            return RosterPlayer(player: summary, starterIndex: starterIndex, isLocked: league.isLocked(entry.playerID, at: now))
        }
        .sorted { ($0.starterIndex ?? .max, $0.player.name) < ($1.starterIndex ?? .max, $1.player.name) }

        return TeamDetailResponse(
            team: try team.response(),
            starterPositions: league.settings.lineupMode.starterPositions,
            players: rosterPlayers,
            openSpots: max(league.settings.rosterSize - roster.entries.count, 0)
        )
    }

    /// RULES.md §7: reverse standings, or reverse draft order before the
    /// first batch.
    static func waiverOrder(_ league: LeagueRosters, on db: any Database) async throws -> [UUID] {
        let teams = try league.league.teams.map(DraftService.fantasyTeam)
        let scores = try await LeagueScores.load(league: league.league, data: league.data, on: db)
        return Waivers.order(teams: teams, scores: scores, isFirstRun: league.league.lastWaiverRunAt == nil)
    }

    /// Changes may not touch locked players (RULES.md §6). Names them in the error.
    private static func requireUnlocked(from old: Roster, to new: Roster, in league: LeagueRosters, now: Date) throws {
        let violations = league.data.schedule.lockViolations(from: old, to: new, pool: league.data.pool, at: now, settings: league.settings)
        let ids = violations.compactMap { violation -> UUID? in
            guard case .playerLocked(let id) = violation else { return nil }
            return id
        }
        try requireUnlocked(ids, in: league, now: now, violations: violations)
    }

    private static func requireUnlocked(_ playerIDs: [UUID], in league: LeagueRosters, now: Date, violations: [LockError]? = nil) throws {
        let locked = playerIDs.filter { league.isLocked($0, at: now) }
        guard !locked.isEmpty else { return }
        let names = locked.compactMap { league.data.pool.players[$0]?.name }
        let violations = violations ?? locked.map(LockError.playerLocked)
        throw APIError(
            status: .conflict,
            reason: "Some players are locked because their game has started. They can't be moved until the round ends.",
            code: APIErrorCode.rosterRejected,
            details: names.map { "\($0) is locked." },
            logDetails: "LockError: \(violations)"
        )
    }

    private static func requireActive(_ league: League) throws {
        switch league.status {
        case .active: return
        case .setup, .drafting: throw rejected("Rosters can't change until the draft is finished.")
        case .complete: throw rejected("The tournament is over, so rosters are final.")
        }
    }

    private static func pendingClaims(teamID: UUID, on db: any Database) async throws -> [WaiverClaimRecord] {
        try await WaiverClaimRecord.query(on: db).filter(\.$team.$id == teamID).filter(\.$status == .pending).all()
    }

    /// In the order the batch will try them (RULES.md §7).
    private static func sortedPending(_ claims: [WaiverClaimRecord]) throws -> [WaiverClaimRecord] {
        let pairs = try claims.map { (record: $0, claim: try $0.claim()) }
        return pairs.sorted { WaiverClaim.teamOrder($0.claim, $1.claim) }.map(\.record)
    }

    private static func names(_ league: LeagueRosters) -> [UUID: String] {
        Dictionary(uniqueKeysWithValues: league.data.players.map { ($0.id, $0.name) })
    }

    static func rejected(_ reason: String, status: HTTPResponseStatus = .conflict) -> APIError {
        APIError(status: status, reason: reason, code: APIErrorCode.rosterRejected)
    }

    static func rejected(_ failure: WaiverFailure) -> APIError {
        let status: HTTPResponseStatus = failure == .unknownPlayer ? .notFound : .conflict
        return APIError(status: status, reason: failure.message, code: APIErrorCode.rosterRejected, logDetails: "WaiverFailure: \(failure)")
    }
}

extension Application {
    private struct RosterServiceKey: StorageKey {
        typealias Value = RosterService
    }

    var rosters: RosterService {
        if let existing = storage[RosterServiceKey.self] { return existing }
        let service = RosterService(events: events, gate: transactionGate)
        storage[RosterServiceKey.self] = service
        return service
    }
}
