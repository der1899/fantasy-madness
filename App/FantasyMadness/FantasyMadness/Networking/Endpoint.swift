import FantasyCore
import Foundation

/// One REST call: method, path, optional query and JSON body, and the type
/// the response decodes to (docs/System_Architecture.md §4.3).
nonisolated struct Endpoint<Response: Decodable & Sendable>: Sendable {
    enum Method: String, Sendable {
        case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE"
    }

    var method: Method
    var path: String
    var query: [URLQueryItem] = []
    var body: Data?

    init(_ method: Method, _ path: String, query: [URLQueryItem] = []) {
        self.method = method
        self.path = path
        self.query = query
    }

    init(_ method: Method, _ path: String, body: some Encodable) throws(APIClientError) {
        self.init(method, path)
        do {
            self.body = try JSONCoding.encoder.encode(body)
        } catch {
            throw .invalidRequest
        }
    }
}

/// For calls that answer `204 No Content`.
nonisolated struct NoContent: Decodable, Sendable {}

// MARK: - Auth

extension Endpoint where Response == AuthResponse {
    static func signup(_ request: SignupRequest) throws(APIClientError) -> Self {
        try Self(.post, "auth/signup", body: request)
    }

    static func login(_ request: LoginRequest) throws(APIClientError) -> Self {
        try Self(.post, "auth/login", body: request)
    }
}

extension Endpoint where Response == UserResponse {
    static var me: Self { Self(.get, "me") }
}

// MARK: - Tournament

extension Endpoint where Response == TournamentResponse {
    static var tournament: Self { Self(.get, "tournament") }
}

// MARK: - Leagues

extension Endpoint where Response == [LeagueResponse] {
    /// Leagues the user has a team in.
    static var leagues: Self { Self(.get, "leagues") }
}

extension Endpoint where Response == LeagueResponse {
    static func league(_ id: UUID) -> Self { Self(.get, "leagues/\(id)") }

    static func createLeague(_ request: CreateLeagueRequest) throws(APIClientError) -> Self {
        try Self(.post, "leagues", body: request)
    }

    /// Commissioner only, during setup.
    static func updateSettings(_ settings: LeagueSettings, league id: UUID) throws(APIClientError) -> Self {
        try Self(.patch, "leagues/\(id)/settings", body: UpdateSettingsRequest(settings: settings))
    }

    /// Commissioner only: fills every open spot with a CPU team.
    static func fillWithCPUTeams(league id: UUID) -> Self { Self(.post, "leagues/\(id)/cpu-teams") }

    /// Commissioner only: the old code stops working.
    static func newInviteCode(league id: UUID) -> Self { Self(.post, "leagues/\(id)/invite-code") }

    static func join(code: String, _ request: JoinLeagueRequest) throws(APIClientError) -> Self {
        try Self(.post, "invites/\(InviteCode.normalized(code))/join", body: request)
    }
}

extension Endpoint where Response == InvitePreviewResponse {
    static func invitePreview(code: String) -> Self { Self(.get, "invites/\(InviteCode.normalized(code))") }
}

// MARK: - Draft

extension Endpoint where Response == DraftResponse {
    /// The draft room: order, picks so far, and who's on the clock.
    static func draft(league id: UUID) -> Self { Self(.get, "leagues/\(id)/draft") }

    /// Commissioner only, once every spot is filled and a tournament is loaded.
    static func startDraft(league id: UUID) -> Self { Self(.post, "leagues/\(id)/draft/start") }

    /// The team on the clock's owner only (RULES.md §4).
    static func makePick(_ playerID: UUID, league id: UUID) throws(APIClientError) -> Self {
        try Self(.post, "leagues/\(id)/draft/picks", body: MakePickRequest(playerID: playerID))
    }

    /// Commissioner only: auto-picks for the team on the clock (RULES.md §4).
    static func forceAutoPick(league id: UUID) -> Self { Self(.post, "leagues/\(id)/draft/force-autopick") }
}

// MARK: - Players

/// Filters for `GET /leagues/:leagueID/players`. Results come best projected
/// tournament points first.
nonisolated struct PlayerQuery: Equatable, Sendable {
    var position: Position?
    var search = ""
    /// `true`: only players no fantasy team has.
    var available: Bool?
    /// `false` hides eliminated players.
    var eliminated: Bool?
    /// Only players with a place on this team's roster (RULES.md §4).
    var fitsTeam: UUID?
    var limit = PlayerListResponse.defaultLimit
    var offset = 0

    var queryItems: [URLQueryItem] {
        var items = [URLQueryItem(name: "limit", value: String(limit)), URLQueryItem(name: "offset", value: String(offset))]
        if let position { items.append(URLQueryItem(name: "position", value: position.rawValue)) }
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { items.append(URLQueryItem(name: "search", value: trimmed)) }
        if let available { items.append(URLQueryItem(name: "available", value: String(available))) }
        if let eliminated { items.append(URLQueryItem(name: "eliminated", value: String(eliminated))) }
        if let fitsTeam { items.append(URLQueryItem(name: "fitsTeam", value: fitsTeam.uuidString)) }
        return items
    }
}

extension Endpoint where Response == PlayerDetailResponse {
    /// One player under the league's settings, with his tournament game log.
    static func player(_ playerID: UUID, league id: UUID) -> Self { Self(.get, "leagues/\(id)/players/\(playerID)") }
}

extension Endpoint where Response == PlayerListResponse {
    static func players(league id: UUID, _ query: PlayerQuery) -> Self {
        Self(.get, "leagues/\(id)/players", query: query.queryItems)
    }
}

// MARK: - Simulation (server in simulation mode only)

extension Endpoint where Response == TournamentResponse {
    static func startSimulation(_ request: StartSimulationRequest) throws(APIClientError) -> Self {
        try Self(.post, "admin/sim/start", body: request)
    }
}

// MARK: - Teams (any member views; the owner changes)

extension Endpoint where Response == TeamRoundsResponse {
    /// A team's lineup and points for each scoring round so far (RULES.md §5.4).
    static func teamRounds(_ teamID: UUID, league id: UUID) -> Self { Self(.get, "leagues/\(id)/teams/\(teamID)/rounds") }
}

extension Endpoint where Response == TeamDetailResponse {
    static func team(_ teamID: UUID, league id: UUID) -> Self { Self(.get, "leagues/\(id)/teams/\(teamID)") }

    /// Moves players between starter slots and the bench (RULES.md §2, §6).
    static func setLineup(_ request: LineupRequest, team teamID: UUID, league id: UUID) throws(APIClientError) -> Self {
        try Self(.put, "leagues/\(id)/teams/\(teamID)/lineup", body: request)
    }

    static func drop(_ playerID: UUID, team teamID: UUID, league id: UUID) throws(APIClientError) -> Self {
        try Self(.post, "leagues/\(id)/teams/\(teamID)/drop", body: DropPlayerRequest(playerID: playerID))
    }

    /// An instant pickup, optionally dropping someone (RULES.md §7).
    static func add(_ request: AddPlayerRequest, team teamID: UUID, league id: UUID) throws(APIClientError) -> Self {
        try Self(.post, "leagues/\(id)/teams/\(teamID)/add", body: request)
    }
}

// MARK: - Waivers

extension Endpoint where Response == WaiversResponse {
    /// The waiver order, the user's pending claims, and the last batch's results.
    static func waivers(league id: UUID) -> Self { Self(.get, "leagues/\(id)/waivers") }
}

extension Endpoint where Response == WaiverClaimResponse {
    /// For the user's own team.
    static func submitClaim(_ request: AddPlayerRequest, league id: UUID) throws(APIClientError) -> Self {
        try Self(.post, "leagues/\(id)/waiver-claims", body: request)
    }
}

extension Endpoint where Response == [WaiverClaimResponse] {
    /// Every pending claim, best first.
    static func reorderClaims(_ claimIDs: [UUID], league id: UUID) throws(APIClientError) -> Self {
        try Self(.put, "leagues/\(id)/waiver-claims/order", body: ClaimOrderRequest(claimIDs: claimIDs))
    }
}

extension Endpoint where Response == NoContent {
    static func cancelClaim(_ claimID: UUID, league id: UUID) -> Self { Self(.delete, "leagues/\(id)/waiver-claims/\(claimID)") }
}

// MARK: - Standings and bracket

extension Endpoint where Response == StandingsResponse {
    /// Best first (RULES.md §11).
    static func standings(league id: UUID) -> Self { Self(.get, "leagues/\(id)/standings") }
}

extension Endpoint where Response == BracketResponse {
    /// Every game so far, by round. The same for every league.
    static var bracket: Self { Self(.get, "tournament/bracket") }
}

extension Endpoint where Response == GameDetailResponse {
    /// One game's box scores under the league's scoring, with each player's fantasy team.
    static func game(_ gameID: UUID, league id: UUID) -> Self { Self(.get, "leagues/\(id)/games/\(gameID)") }
}

// MARK: - Simulation controls (server in simulation mode only)

extension Endpoint where Response == SimulationStatusResponse {
    static var simulationStatus: Self { Self(.get, "admin/sim") }

    /// Jumps tournament time forward; everything in between happens in order.
    static func advanceSimulation(_ request: AdvanceSimulationRequest) throws(APIClientError) -> Self {
        try Self(.post, "admin/sim/advance", body: request)
    }

    /// 0 pauses; 60 makes one real minute one tournament hour.
    static func setSimulationSpeed(_ speed: Double) throws(APIClientError) -> Self {
        try Self(.post, "admin/sim/speed", body: SetSimulationSpeedRequest(speed: speed))
    }
}

extension Endpoint where Response == NoContent {
    /// Replaces a box score; every score updates (RULES.md §5.4).
    static func correctStats(_ request: StatCorrectionRequest) throws(APIClientError) -> Self {
        try Self(.post, "admin/sim/stat-correction", body: request)
    }
}
