import FantasyCore
import Fluent
import Vapor

/// Where a rostered player sat when his game tipped off. Decides whether his
/// points count as starter or bench points (RULES.md §5.4).
final class LineupSnapshotRecord: Model, @unchecked Sendable {
    static let schema = "lineup_snapshots"

    @ID(key: .id) var id: UUID?
    @Parent(key: "league_id") var league: League
    @Parent(key: "team_id") var team: LeagueTeam
    @Field(key: "player_id") var playerID: UUID
    @Field(key: "game_id") var gameID: UUID
    @Field(key: "is_starter") var isStarter: Bool

    init() {}

    init(leagueID: UUID, snapshot: LineupSnapshot) {
        self.$league.id = leagueID
        self.$team.id = snapshot.fantasyTeamID
        self.playerID = snapshot.playerID
        self.gameID = snapshot.gameID
        self.isStarter = snapshot.isStarter
    }

    var snapshot: LineupSnapshot {
        LineupSnapshot(fantasyTeamID: $team.id, playerID: playerID, gameID: gameID, isStarter: isStarter)
    }
}

/// A round whose unlock processing (CPU moves and the claims batch) has run
/// for a league, so it never runs twice (RULES.md §6, §7, §10).
final class RoundUnlockRecord: Model, @unchecked Sendable {
    static let schema = "round_unlocks"

    @ID(key: .id) var id: UUID?
    @Parent(key: "league_id") var league: League
    @Field(key: "round") var round: TournamentRound
    /// Tournament time the round unlocked.
    @Field(key: "unlocked_at") var unlockedAt: Date

    init() {}

    init(leagueID: UUID, round: TournamentRound, at time: Date) {
        self.$league.id = leagueID
        self.round = round
        self.unlockedAt = time
    }
}

/// Adds lineup snapshots, processed unlocks, and the simulated time.
struct CreateGameLoopTables: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(TournamentStateRecord.schema)
            .field("sim_time", .datetime)
            .update()

        try await database.schema(LineupSnapshotRecord.schema)
            .id()
            .field("league_id", .uuid, .required, .references(League.schema, .id, onDelete: .cascade))
            .field("team_id", .uuid, .required, .references(LeagueTeam.schema, .id, onDelete: .cascade))
            .field("player_id", .uuid, .required)
            .field("game_id", .uuid, .required)
            .field("is_starter", .bool, .required)
            .unique(on: "league_id", "player_id", "game_id")
            .create()

        try await database.schema(RoundUnlockRecord.schema)
            .id()
            .field("league_id", .uuid, .required, .references(League.schema, .id, onDelete: .cascade))
            .field("round", .string, .required)
            .field("unlocked_at", .datetime, .required)
            .unique(on: "league_id", "round")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(RoundUnlockRecord.schema).delete()
        try await database.schema(LineupSnapshotRecord.schema).delete()
        try await database.schema(TournamentStateRecord.schema).deleteField("sim_time").update()
    }
}

/// A league's starter and bench totals, computed from snapshots and raw box
/// scores every time, so stat corrections always apply (RULES.md §5.4).
enum LeagueScores {
    static func load(league: League, data: TournamentData, on db: any Database) async throws -> [UUID: TeamScore] {
        let snapshots = try await LineupSnapshotRecord.query(on: db)
            .filter(\.$league.$id == league.requireID())
            .all()
            .map(\.snapshot)
        let scoring = ScoringData(
            ncaaTeams: data.teams, players: data.players, games: data.games, stats: data.stats, snapshots: snapshots
        )
        return league.settings.teamScores(scoring)
    }
}
