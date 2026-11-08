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
