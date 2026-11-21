import FantasyCore
import Fluent
import Vapor

/// A league's rosters with the tournament data needed to check them against
/// FantasyCore's rules: who owns whom, locks, eliminations, and drop waits.
struct LeagueRosters {
    let league: League
    let leagueID: UUID
    let data: TournamentData
    private(set) var rosters: [UUID: Roster]
    /// The latest drop time for each player (RULES.md §7 drop wait).
    let lastDropped: [UUID: Date]

    var settings: LeagueSettings { league.settings }

    /// For a member of the league; 404 otherwise.
    static func load(leagueID: UUID, userID: UUID, on db: any Database) async throws -> LeagueRosters {
        try await load(league: LeagueController.loadLeague(leagueID, forMember: userID, on: db), on: db)
    }

    /// `league` must have its teams loaded.
    static func load(league: League, on db: any Database) async throws -> LeagueRosters {
        let leagueID = try league.requireID()
        let data = try await TournamentData.load(on: db)

        var rosters = Dictionary(uniqueKeysWithValues: try league.teams.map { (try $0.requireID(), Roster(teamID: try $0.requireID())) })
        for record in try await RosterEntryRecord.query(on: db).filter(\.$league.$id == leagueID).all() {
            rosters[record.$team.id, default: Roster(teamID: record.$team.id)].entries.append(record.entry)
        }

        var lastDropped: [UUID: Date] = [:]
        let drops = try await TransactionRecord.query(on: db)
            .filter(\.$league.$id == leagueID)
            .filter(\.$kind == .drop)
            .all()
        for drop in drops where drop.occurredAt > (lastDropped[drop.playerID] ?? .distantPast) {
            lastDropped[drop.playerID] = drop.occurredAt
        }
        return LeagueRosters(league: league, leagueID: leagueID, data: data, rosters: rosters, lastDropped: lastDropped)
    }

    // MARK: - Reading

    /// Player → the fantasy team that has him.
    var owners: [UUID: UUID] {
        var owners: [UUID: UUID] = [:]
        for (teamID, roster) in rosters {
            for entry in roster.entries { owners[entry.playerID] = teamID }
        }
        return owners
    }

    func team(_ teamID: UUID) throws -> LeagueTeam {
        guard let team = league.teams.first(where: { $0.id == teamID }) else {
            throw APIError(status: .notFound, reason: "Team not found.")
        }
        return team
    }

    /// The team, if `userID` owns it: 404 if it's not in the league, 403 if
    /// it belongs to someone else.
    func ownedTeam(_ teamID: UUID, by userID: UUID) throws -> LeagueTeam {
        let team = try team(teamID)
        guard team.$owner.id == userID else {
            throw APIError(status: .forbidden, reason: "You can only change your own team.")
        }
        return team
    }

    func player(_ id: UUID) throws -> Player {
        guard let player = data.pool.players[id] else { throw APIError(status: .notFound, reason: "Player not found.") }
        return player
    }

    func isLocked(_ playerID: UUID, at now: Date) -> Bool {
        guard let player = data.pool.players[playerID] else { return false }
        return data.schedule.isLocked(player, at: now, settings: settings)
    }

    /// Unowned and in a drop wait (RULES.md §7).
    func isClaimOnly(_ playerID: UUID, at now: Date) -> Bool {
        owners[playerID] == nil
            && settings.isClaimOnly(droppedAt: lastDropped[playerID], lastBatchAt: league.lastWaiverRunAt, now: now)
    }

    /// Players with projections under the league's settings (RULES.md §5.3),
    /// who has them, and whether they're claim-only.
    func summaries(for players: [Player], at now: Date) -> [PlayerSummary] {
        let pool = data.pool
        let owners = owners
        let tournamentPoints = settings.projectedRemainingPoints(for: players, pool: pool, schedule: data.schedule)
        return players.compactMap { player in
            guard let school = pool.ncaaTeams[player.ncaaTeamID] else { return nil }
            return PlayerSummary(
                id: player.id,
                name: player.name,
                position: player.position,
                school: school.response,
                seasonAverages: player.seasonAverages,
                projectedPointsPerGame: settings.projectedPoints(for: player.seasonAverages, seed: school.seed),
                projectedTournamentPoints: tournamentPoints[player.id] ?? 0,
                fantasyTeamID: owners[player.id],
                isClaimOnly: owners[player.id] == nil
                    && settings.isClaimOnly(droppedAt: lastDropped[player.id], lastBatchAt: league.lastWaiverRunAt, now: now)
            )
        }
    }

    // MARK: - Writing

    /// Saves `newRosters` for the teams it includes: removes players who left,
    /// moves players who changed slots, and adds new ones. Removals go first
    /// so a player can change teams in one save (the database allows each
    /// player on only one team per league).
    mutating func save(_ newRosters: [UUID: Roster], on db: any Database) async throws {
        let records = try await RosterEntryRecord.query(on: db)
            .filter(\.$league.$id == leagueID)
            .filter(\.$team.$id ~~ Array(newRosters.keys))
            .all()
        let recordsByTeam = Dictionary(grouping: records, by: { $0.$team.id })

        var toCreate: [RosterEntryRecord] = []
        for (teamID, roster) in newRosters {
            let existing = recordsByTeam[teamID] ?? []
            let wanted = Dictionary(roster.entries.map { ($0.playerID, $0.slot) }, uniquingKeysWith: { first, _ in first })
            for record in existing where wanted[record.playerID] == nil {
                try await record.delete(on: db)
            }
            for record in existing {
                guard let slot = wanted[record.playerID], slot != record.slot else { continue }
                record.slot = slot
                try await record.save(on: db)
            }
            let existingIDs = Set(existing.map(\.playerID))
            for entry in roster.entries where !existingIDs.contains(entry.playerID) {
                toCreate.append(RosterEntryRecord(leagueID: leagueID, teamID: teamID, entry: entry))
            }
            rosters[teamID] = roster
        }
        for record in toCreate {
            try await record.create(on: db)
        }
    }
}
