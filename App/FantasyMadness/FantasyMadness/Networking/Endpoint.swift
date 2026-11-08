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
    /// Commissioner only, once every spot is filled and a tournament is loaded.
    static func startDraft(league id: UUID) -> Self { Self(.post, "leagues/\(id)/draft/start") }
}

// MARK: - Simulation (server in simulation mode only)

extension Endpoint where Response == TournamentResponse {
    static func startSimulation(_ request: StartSimulationRequest) throws(APIClientError) -> Self {
        try Self(.post, "admin/sim/start", body: request)
    }
}
