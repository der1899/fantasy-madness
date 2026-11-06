import FantasyCore
import Fluent
import Vapor

// Database rows for the tournament. Named `…Record` to avoid clashing with the
// FantasyCore types they convert to (`NCAATeam`, `Player`, `Game`,
// `PlayerGameStats`). The server keeps one tournament at a time.

/// The one row describing the loaded tournament.
final class TournamentStateRecord: Model, @unchecked Sendable {
    static let schema = "tournament_state"

    @ID(key: .id) var id: UUID?
    /// The mock tournament's seed, as a string (SQLite integers are signed 64-bit).
    @OptionalField(key: "seed") var seed: String?
    /// How many simulation events have been played. With `seed`, enough to
    /// rebuild the simulation after a restart.
    @Field(key: "events_played") var eventsPlayed: Int
    /// The simulated clock's time when last saved. Added by `CreateGameLoopTables`.
    @OptionalField(key: "sim_time") var simTime: Date?
    @Timestamp(key: "started_at", on: .create) var startedAt: Date?

    init() {}

    init(seed: UInt64?) {
        self.seed = seed.map(String.init)
        self.eventsPlayed = 0
    }
}

final class NCAATeamRecord: Model, @unchecked Sendable {
    static let schema = "ncaa_teams"

    @ID(key: .id) var id: UUID?
    @Field(key: "name") var name: String
    @Field(key: "seed") var seed: Int
    @Field(key: "region") var region: String
    @Field(key: "is_eliminated") var isEliminated: Bool

    init() {}

    init(_ team: NCAATeam) {
        self.id = team.id
        self.name = team.name
        self.seed = team.seed
        self.region = team.region
        self.isEliminated = team.isEliminated
    }

    func model() throws -> NCAATeam {
        NCAATeam(id: try requireID(), name: name, seed: seed, region: region, isEliminated: isEliminated)
    }
}

final class PlayerRecord: Model, @unchecked Sendable {
    static let schema = "players"

    @ID(key: .id) var id: UUID?
    @Parent(key: "ncaa_team_id") var ncaaTeam: NCAATeamRecord
    @Field(key: "name") var name: String
    @Field(key: "position") var position: Position
    @Field(key: "season_averages") var seasonAverages: SeasonAverages

    init() {}

    init(_ player: Player) {
        self.id = player.id
        self.$ncaaTeam.id = player.ncaaTeamID
        self.name = player.name
        self.position = player.position
        self.seasonAverages = player.seasonAverages
    }

    func model() throws -> Player {
        Player(id: try requireID(), name: name, ncaaTeamID: $ncaaTeam.id, position: position, seasonAverages: seasonAverages)
    }
}

final class GameRecord: Model, @unchecked Sendable {
    static let schema = "games"

    @ID(key: .id) var id: UUID?
    @Field(key: "round") var round: TournamentRound
    @Field(key: "first_team_id") var firstTeamID: UUID
    @Field(key: "second_team_id") var secondTeamID: UUID
    @Field(key: "tip_off") var tipOff: Date
    @Field(key: "status") var status: GameStatus
    @OptionalField(key: "winner_id") var winnerID: UUID?
    @OptionalField(key: "ended_at") var endedAt: Date?

    init() {}

    init(_ game: Game) {
        self.id = game.id
        update(from: game)
    }

    func update(from game: Game) {
        round = game.round
        firstTeamID = game.firstTeamID
        secondTeamID = game.secondTeamID
        tipOff = game.tipOff
        status = game.status
        winnerID = game.winnerID
        endedAt = game.endedAt
    }

    func model() throws -> Game {
        Game(
            id: try requireID(), round: round, firstTeamID: firstTeamID, secondTeamID: secondTeamID,
            tipOff: tipOff, status: status, winnerID: winnerID, endedAt: endedAt
        )
    }
}

/// Raw box scores. Fantasy points are always computed from these, never stored,
/// so stat corrections apply everywhere (docs/System_Architecture.md §5).
final class PlayerGameStatsRecord: Model, @unchecked Sendable {
    static let schema = "player_game_stats"

    @ID(key: .id) var id: UUID?
    @Field(key: "player_id") var playerID: UUID
    @Field(key: "game_id") var gameID: UUID
    @Field(key: "stats") var stats: StatLine

    init() {}

    init(_ line: PlayerGameStats) {
        self.playerID = line.playerID
        self.gameID = line.gameID
        self.stats = line.stats
    }

    func model() -> PlayerGameStats {
        PlayerGameStats(playerID: playerID, gameID: gameID, stats: stats)
    }
}

struct CreateTournamentTables: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(TournamentStateRecord.schema)
            .id()
            .field("seed", .string)
            .field("events_played", .int, .required)
            .field("started_at", .datetime)
            .create()

        try await database.schema(NCAATeamRecord.schema)
            .id()
            .field("name", .string, .required)
            .field("seed", .int, .required)
            .field("region", .string, .required)
            .field("is_eliminated", .bool, .required)
            .create()

        try await database.schema(PlayerRecord.schema)
            .id()
            .field("ncaa_team_id", .uuid, .required, .references(NCAATeamRecord.schema, .id, onDelete: .cascade))
            .field("name", .string, .required)
            .field("position", .string, .required)
            .field("season_averages", .json, .required)
            .create()

        try await database.schema(GameRecord.schema)
            .id()
            .field("round", .string, .required)
            .field("first_team_id", .uuid, .required, .references(NCAATeamRecord.schema, .id, onDelete: .cascade))
            .field("second_team_id", .uuid, .required, .references(NCAATeamRecord.schema, .id, onDelete: .cascade))
            .field("tip_off", .datetime, .required)
            .field("status", .string, .required)
            .field("winner_id", .uuid)
            .field("ended_at", .datetime)
            .create()

        try await database.schema(PlayerGameStatsRecord.schema)
            .id()
            .field("player_id", .uuid, .required, .references(PlayerRecord.schema, .id, onDelete: .cascade))
            .field("game_id", .uuid, .required, .references(GameRecord.schema, .id, onDelete: .cascade))
            .field("stats", .json, .required)
            .unique(on: "player_id", "game_id")
            .create()
    }

    func revert(on database: any Database) async throws {
        for schema in [PlayerGameStatsRecord.schema, GameRecord.schema, PlayerRecord.schema,
                       NCAATeamRecord.schema, TournamentStateRecord.schema] {
            try await database.schema(schema).delete()
        }
    }
}
