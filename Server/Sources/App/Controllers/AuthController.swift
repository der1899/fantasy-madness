import FantasyCore
import Fluent
import JWT
import Vapor

/// `POST /auth/signup`, `POST /auth/login`, and `GET /me`.
struct AuthController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let auth = routes.grouped("auth")
        auth.post("signup", use: signup)
        auth.post("login", use: login)

        routes.grouped(UserToken.authenticator(), UserToken.guardMiddleware())
            .get("me", use: me)
    }

    /// Creates an account and logs it in. 201 on success, 400 for an invalid
    /// username or password, 409 if the username is taken.
    @Sendable
    func signup(req: Request) async throws -> Response {
        let body = try req.content.decode(SignupRequest.self)
        let username = Self.normalized(body.username)

        guard SignupRequest.usernameLengthRange.contains(username.count),
              username.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
        else {
            throw APIError(status: .badRequest, reason: "Usernames are 3–30 letters, numbers, or underscores.")
        }
        guard body.password.count >= SignupRequest.minimumPasswordLength else {
            throw APIError(status: .badRequest, reason: "Passwords must be at least \(SignupRequest.minimumPasswordLength) characters.")
        }
        guard try await User.query(on: req.db).filter(\.$username == username).first() == nil else {
            throw APIError(status: .conflict, reason: "That username is taken.")
        }

        let user = User(username: username, passwordHash: try await req.password.async.hash(body.password))
        do {
            try await user.save(on: req.db)
        } catch let error as any DatabaseError where error.isConstraintFailure {
            // Someone took the name between the check above and this save.
            throw APIError(status: .conflict, reason: "That username is taken.")
        }
        return try await authResponse(for: user, req: req).encodeResponse(status: .created, for: req)
    }

    /// 200 with a token, or 401. The same message is used for an unknown
    /// username and a wrong password, so logins don't reveal which accounts exist.
    @Sendable
    func login(req: Request) async throws -> AuthResponse {
        let body = try req.content.decode(LoginRequest.self)
        let invalid = APIError(status: .unauthorized, reason: "Invalid username or password.")

        guard let user = try await User.query(on: req.db).filter(\.$username == Self.normalized(body.username)).first() else {
            throw invalid
        }
        guard try await req.password.async.verify(body.password, created: user.passwordHash) else {
            throw invalid
        }
        return try await authResponse(for: user, req: req)
    }

    @Sendable
    func me(req: Request) async throws -> UserResponse {
        guard let user = try await User.find(try req.authenticatedUserID(), on: req.db) else {
            throw APIError.signedOut(logDetails: "The token's user no longer exists.")
        }
        return try user.response()
    }

    private func authResponse(for user: User, req: Request) async throws -> AuthResponse {
        let token = UserToken(userID: try user.requireID())
        return AuthResponse(
            token: try await req.jwt.sign(token),
            expiresAt: token.expiration.value,
            user: try user.response()
        )
    }

    static func normalized(_ username: String) -> String {
        username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
