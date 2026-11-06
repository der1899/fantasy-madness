import FantasyCore
import Fluent
import Vapor

/// One pick in a league's draft, in order. A `nil` player means the pick was
/// skipped because no available player fit the team (RULES.md §4).
final class DraftPickRecord: Model, @unchecked Sendable {
    static let schema = "draft_picks"

    @ID(key: .id) var id: UUID?
    @Parent(key: "league_id") var league: League
    /// 1-based position in the whole draft.
    @Field(key: "overall") var overall: Int
    @Parent(key: "team_id") var team: LeagueTeam
    @OptionalField(key: "player_id") var playerID: UUID?
    @Field(key: "is_auto_pick") var isAutoPick: Bool
    @Timestamp(key: "picked_at", on: .create) var pickedAt: Date?

    init() {}

    init(leagueID: UUID, slot: DraftSlot, playerID: UUID?, isAutoPick: Bool) {
        self.$league.id = leagueID
        self.overall = slot.overall
        self.$team.id = slot.teamID
        self.playerID = playerID
        self.isAutoPick = isAutoPick
    }

    var event: Draft.Event {
        playerID.map { .pick(playerID: $0, isAutoPick: isAutoPick) } ?? .skip
    }
}

/// A player on a fantasy team. During the draft these are written as picks are
/// made; afterward they're the source of truth for rosters.
final class RosterEntryRecord: Model, @unchecked Sendable {
    static let schema = "roster_entries"

    @ID(key: .id) var id: UUID?
    @Parent(key: "league_id") var league: League
    @Parent(key: "team_id") var team: LeagueTeam
    @Field(key: "player_id") var playerID: UUID
    /// Index into the lineup's starter positions; `nil` for the bench.
    @OptionalField(key: "starter_index") var starterIndex: Int?

    init() {}

    init(leagueID: UUID, teamID: UUID, entry: RosterEntry) {
        self.$league.id = leagueID
        self.$team.id = teamID
        self.playerID = entry.playerID
        self.slot = entry.slot
    }

    var slot: RosterSlot {
        get { starterIndex.map { .starter($0) } ?? .bench }
        set {
            if case .starter(let index) = newValue { starterIndex = index } else { starterIndex = nil }
        }
    }

    var entry: RosterEntry {
        RosterEntry(playerID: playerID, slot: slot)
    }
}

/// Adds the draft: picks, rosters, and the pick deadline on leagues.
struct CreateDraftTables: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(League.schema)
            .field("pick_deadline", .datetime)
            .update()

        try await database.schema(DraftPickRecord.schema)
            .id()
            .field("league_id", .uuid, .required, .references(League.schema, .id, onDelete: .cascade))
            .field("overall", .int, .required)
            .field("team_id", .uuid, .required, .references(LeagueTeam.schema, .id, onDelete: .cascade))
            .field("player_id", .uuid)
            .field("is_auto_pick", .bool, .required)
            .field("picked_at", .datetime)
            .unique(on: "league_id", "overall")
            .create()

        try await database.schema(RosterEntryRecord.schema)
            .id()
            .field("league_id", .uuid, .required, .references(League.schema, .id, onDelete: .cascade))
            .field("team_id", .uuid, .required, .references(LeagueTeam.schema, .id, onDelete: .cascade))
            .field("player_id", .uuid, .required)
            .field("starter_index", .int)
            // RULES.md §2: a player can be on only one team per league.
            .unique(on: "league_id", "player_id")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(RosterEntryRecord.schema).delete()
        try await database.schema(DraftPickRecord.schema).delete()
        try await database.schema(League.schema).deleteField("pick_deadline").update()
    }
}
