import FantasyCore
import Fluent
import Vapor

/// A fantasy team in a league. Named `LeagueTeam` to avoid clashing with
/// FantasyCore's `FantasyTeam`, which the rules code uses.
final class LeagueTeam: Model, @unchecked Sendable {
    static let schema = "league_teams"

    @ID(key: .id) var id: UUID?
    @Parent(key: "league_id") var league: League
    @Field(key: "name") var name: String
    /// `nil` for CPU teams (RULES.md §10).
    @OptionalParent(key: "owner_id") var owner: User?
    /// Set when the draft starts (RULES.md §4).
    @OptionalField(key: "draft_position") var draftPosition: Int?
    /// 1 for the first team in the league, 2 for the next, and so on. Keeps
    /// listings in a stable order.
    @Field(key: "join_order") var joinOrder: Int

    init() {}

    init(id: UUID? = nil, leagueID: UUID, name: String, ownerID: UUID?, joinOrder: Int) {
        self.id = id
        self.$league.id = leagueID
        self.name = name
        self.$owner.id = ownerID
        self.joinOrder = joinOrder
    }

    func response() throws -> TeamResponse {
        TeamResponse(id: try requireID(), name: name, ownerUserID: $owner.id, draftPosition: draftPosition)
    }
}

struct CreateLeagueTeams: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(LeagueTeam.schema)
            .id()
            .field("league_id", .uuid, .required, .references(League.schema, .id, onDelete: .cascade))
            .field("name", .string, .required)
            .field("owner_id", .uuid, .references(User.schema, .id))
            .field("draft_position", .int)
            .field("join_order", .int, .required)
            // RULES.md §1: one team per user per league. CPU teams have no
            // owner, and NULLs don't count as duplicates.
            .unique(on: "league_id", "owner_id")
            .unique(on: "league_id", "join_order")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(LeagueTeam.schema).delete()
    }
}
