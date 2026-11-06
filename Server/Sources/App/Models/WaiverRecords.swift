import FantasyCore
import Fluent
import Vapor

/// A waiver claim (RULES.md §7). Pending claims are visible only to the
/// team's owner; decided claims are visible to the league.
final class WaiverClaimRecord: Model, @unchecked Sendable {
    static let schema = "waiver_claims"

    @ID(key: .id) var id: UUID?
    @Parent(key: "league_id") var league: League
    @Parent(key: "team_id") var team: LeagueTeam
    @Field(key: "add_player_id") var addPlayerID: UUID
    @OptionalField(key: "drop_player_id") var dropPlayerID: UUID?
    /// The team's own ranking; 1 is tried first.
    @OptionalField(key: "rank") var rank: Int?
    @Timestamp(key: "submitted_at", on: .create) var submittedAt: Date?
    @Field(key: "status") var status: ClaimStatus
    @OptionalField(key: "failure_reason") var failureReason: String?
    @OptionalField(key: "processed_at") var processedAt: Date?

    init() {}

    init(leagueID: UUID, teamID: UUID, addPlayerID: UUID, dropPlayerID: UUID?) {
        self.$league.id = leagueID
        self.$team.id = teamID
        self.addPlayerID = addPlayerID
        self.dropPlayerID = dropPlayerID
        self.status = .pending
    }

    func claim() throws -> WaiverClaim {
        WaiverClaim(
            id: try requireID(), teamID: $team.id, addPlayerID: addPlayerID, dropPlayerID: dropPlayerID,
            submittedAt: submittedAt ?? .distantPast, rank: rank
        )
    }

    func response(names: [UUID: String]) throws -> WaiverClaimResponse {
        WaiverClaimResponse(
            id: try requireID(),
            teamID: $team.id,
            addPlayer: PlayerReference(id: addPlayerID, name: names[addPlayerID] ?? "Unknown player"),
            dropPlayer: dropPlayerID.map { PlayerReference(id: $0, name: names[$0] ?? "Unknown player") },
            rank: rank,
            submittedAt: submittedAt ?? .distantPast,
            status: status,
            failureReason: failureReason,
            processedAt: processedAt
        )
    }
}

/// A history of adds and drops. The latest drop of an unowned player starts
/// his drop wait (RULES.md §7).
final class TransactionRecord: Model, @unchecked Sendable {
    static let schema = "transactions"

    enum Kind: String, Codable {
        case add
        case drop
    }

    @ID(key: .id) var id: UUID?
    @Parent(key: "league_id") var league: League
    @Parent(key: "team_id") var team: LeagueTeam
    @Field(key: "kind") var kind: Kind
    @Field(key: "player_id") var playerID: UUID
    /// True when this came from a waiver claim rather than an instant move.
    @Field(key: "via_claim") var viaClaim: Bool
    /// Tournament time of the move; drop waits are measured from it.
    @Field(key: "occurred_at") var occurredAt: Date

    init() {}

    init(leagueID: UUID, teamID: UUID, kind: Kind, playerID: UUID, viaClaim: Bool, at time: Date) {
        self.$league.id = leagueID
        self.$team.id = teamID
        self.kind = kind
        self.playerID = playerID
        self.viaClaim = viaClaim
        self.occurredAt = time
    }
}

/// Adds waiver claims, transactions, and the last batch time on leagues.
struct CreateWaiverTables: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(League.schema)
            .field("last_waiver_run_at", .datetime)
            .update()

        try await database.schema(WaiverClaimRecord.schema)
            .id()
            .field("league_id", .uuid, .required, .references(League.schema, .id, onDelete: .cascade))
            .field("team_id", .uuid, .required, .references(LeagueTeam.schema, .id, onDelete: .cascade))
            .field("add_player_id", .uuid, .required)
            .field("drop_player_id", .uuid)
            .field("rank", .int)
            .field("submitted_at", .datetime)
            .field("status", .string, .required)
            .field("failure_reason", .string)
            .field("processed_at", .datetime)
            .create()

        try await database.schema(TransactionRecord.schema)
            .id()
            .field("league_id", .uuid, .required, .references(League.schema, .id, onDelete: .cascade))
            .field("team_id", .uuid, .required, .references(LeagueTeam.schema, .id, onDelete: .cascade))
            .field("kind", .string, .required)
            .field("player_id", .uuid, .required)
            .field("via_claim", .bool, .required)
            .field("occurred_at", .datetime, .required)
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(TransactionRecord.schema).delete()
        try await database.schema(WaiverClaimRecord.schema).delete()
        try await database.schema(League.schema).deleteField("last_waiver_run_at").update()
    }
}
