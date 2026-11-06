import FantasyCore
import Fluent
import Vapor

final class League: Model, @unchecked Sendable {
    static let schema = "leagues"

    @ID(key: .id) var id: UUID?
    @Field(key: "name") var name: String
    /// Stored as its raw string, which works the same on SQLite and Postgres.
    @Field(key: "status") var status: LeagueStatus
    @Parent(key: "commissioner_id") var commissioner: User
    /// Stored as one JSON column; always read and saved as a whole.
    @Field(key: "settings") var settings: LeagueSettings
    /// Lets non-members preview and join. Unique; the commissioner can replace it.
    @Field(key: "invite_code") var inviteCode: String
    /// When the team on the clock gets an auto-pick. `nil` outside the draft or
    /// with no pick timer. Added by `CreateDraftTables`.
    @OptionalField(key: "pick_deadline") var pickDeadline: Date?
    /// When the last claims batch ran; `nil` before the first one
    /// (RULES.md §7). Added by `CreateWaiverTables`.
    @OptionalField(key: "last_waiver_run_at") var lastWaiverRunAt: Date?
    @Children(for: \.$league) var teams: [LeagueTeam]
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(id: UUID? = nil, name: String, commissionerID: UUID, settings: LeagueSettings) {
        self.id = id
        self.name = name
        self.status = .setup
        self.$commissioner.id = commissionerID
        self.settings = settings
        self.inviteCode = Self.newInviteCode()
    }

    /// A fresh code from the system's secure random generator.
    static func newInviteCode() -> String {
        var generator = SystemRandomNumberGenerator()
        return InviteCode.generate(using: &generator)
    }

    /// The league as `viewerID` sees it. Only the commissioner gets the invite
    /// code. `teams` must already be loaded; they're listed in the order they joined.
    func response(for viewerID: UUID) throws -> LeagueResponse {
        LeagueResponse(
            id: try requireID(),
            name: name,
            status: status,
            commissionerUserID: $commissioner.id,
            settings: settings,
            teams: try teams
                .sorted { ($0.joinOrder, $0.name) < ($1.joinOrder, $1.name) }
                .map { try $0.response() },
            inviteCode: viewerID == $commissioner.id ? inviteCode : nil
        )
    }
}

struct CreateLeagues: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(League.schema)
            .id()
            .field("name", .string, .required)
            .field("status", .string, .required)
            .field("commissioner_id", .uuid, .required, .references(User.schema, .id))
            .field("settings", .json, .required)
            .field("invite_code", .string, .required)
            .field("created_at", .datetime)
            .unique(on: "invite_code")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(League.schema).delete()
    }
}
