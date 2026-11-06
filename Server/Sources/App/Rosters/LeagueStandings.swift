import FantasyCore
import Fluent
import Vapor

/// Standings and per-player scoring, computed from lineup snapshots and raw
/// box scores with FantasyCore's rules (RULES.md §5.4, §11). The same totals
/// drive the waiver order.
enum LeagueStandings {
    static func snapshots(for league: LeagueRosters, on db: any Database) async throws -> [LineupSnapshot] {
        try await LineupSnapshotRecord.query(on: db)
            .filter(\.$league.$id == league.leagueID)
            .all()
            .map(\.snapshot)
    }

    static func standings(for league: LeagueRosters, snapshots: [LineupSnapshot]) throws -> StandingsResponse {
        let data = league.data
        let settings = league.settings
        func scores(_ snapshots: [LineupSnapshot]) -> [UUID: TeamScore] {
            settings.teamScores(ScoringData(
                ncaaTeams: data.teams, players: data.players, games: data.games, stats: data.stats, snapshots: snapshots
            ))
        }

        let totals = scores(snapshots)
        let roundOfGame = Dictionary(uniqueKeysWithValues: data.games.map { ($0.id, $0.round) })
        let snapshotsByRound = Dictionary(grouping: snapshots) { roundOfGame[$0.gameID] }
        let byRound: [(TournamentRound, [UUID: TeamScore])] = TournamentRound.allCases.compactMap { round in
            guard settings.countsForScoring(round), let roundSnapshots = snapshotsByRound[round] else { return nil }
            return (round, scores(roundSnapshots))
        }

        let teams = try league.league.teams.map(DraftService.fantasyTeam)
        let ranked = Standings.rank(teams: teams, scores: totals)
        let records = Dictionary(uniqueKeysWithValues: try league.league.teams.map { (try $0.requireID(), $0) })

        let rows = try ranked.compactMap { standing -> StandingRow? in
            guard let record = records[standing.teamID] else { return nil }
            let roster = league.rosters[standing.teamID] ?? Roster(teamID: standing.teamID)
            let rostered = roster.entries.compactMap { data.pool.players[$0.playerID] }
            let starters = roster.entries.filter(\.slot.isStarter).compactMap { data.pool.players[$0.playerID] }
            let projections = settings.projectedRemainingPoints(for: starters, pool: data.pool, schedule: data.schedule)
            return StandingRow(
                rank: standing.rank,
                team: try record.response(),
                starterPoints: standing.score.starterPoints,
                benchPoints: standing.score.benchPoints,
                pointsByRound: byRound.map { round, scores in
                    let score = scores[standing.teamID] ?? .zero
                    return RoundPoints(round: round, starterPoints: score.starterPoints, benchPoints: score.benchPoints)
                },
                playersAlive: rostered.count(where: { !data.pool.isEliminated($0) }),
                projectedPointsRemaining: projections.values.reduce(0, +)
            )
        }
        let champions = league.league.status == .complete ? Standings.champions(ranked) : []
        return StandingsResponse(status: league.league.status, rows: rows, champions: champions)
    }

    /// Points each player earned for `teamID`, most first, including players
    /// the team has since dropped.
    static func contributions(of teamID: UUID, in league: LeagueRosters, snapshots: [LineupSnapshot]) -> [PlayerContribution] {
        let data = league.data
        let settings = league.settings
        let games = Dictionary(uniqueKeysWithValues: data.games.map { ($0.id, $0) })
        var stats: [String: StatLine] = [:]
        for line in data.stats { stats["\(line.playerID)-\(line.gameID)"] = line.stats }

        var starter: [UUID: Decimal] = [:]
        var bench: [UUID: Decimal] = [:]
        for snapshot in snapshots where snapshot.fantasyTeamID == teamID {
            guard let game = games[snapshot.gameID], settings.countsForScoring(game.round),
                  let player = data.pool.players[snapshot.playerID], let seed = data.pool.seed(of: player),
                  let line = stats["\(snapshot.playerID)-\(snapshot.gameID)"]
            else { continue }
            let points = settings.points(for: line, seed: seed)
            if snapshot.isStarter { starter[player.id, default: 0] += points } else { bench[player.id, default: 0] += points }
        }

        let onRoster = Set((league.rosters[teamID]?.entries ?? []).map(\.playerID))
        return Set(starter.keys).union(bench.keys).compactMap { id -> PlayerContribution? in
            guard let player = data.pool.players[id] else { return nil }
            return PlayerContribution(
                player: PlayerReference(id: id, name: player.name),
                starterPoints: starter[id] ?? 0,
                benchPoints: bench[id] ?? 0,
                isOnRoster: onRoster.contains(id)
            )
        }
        .sorted { ($0.starterPoints + $0.benchPoints, $1.player.name) > ($1.starterPoints + $1.benchPoints, $0.player.name) }
    }
}

/// `GET /leagues/:leagueID/standings`. Members only.
struct StandingsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.grouped("leagues", ":leagueID", "standings").get(use: show)
    }

    @Sendable
    func show(req: Request) async throws -> StandingsResponse {
        let league = try await LeagueRosters.load(leagueID: LeagueController.leagueID(req), userID: req.authenticatedUserID(), on: req.db)
        let snapshots = try await LeagueStandings.snapshots(for: league, on: req.db)
        return try LeagueStandings.standings(for: league, snapshots: snapshots)
    }
}
