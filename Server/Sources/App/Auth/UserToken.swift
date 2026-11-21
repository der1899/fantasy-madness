import JWT
import Vapor

/// The signed login token. Send it as `Authorization: Bearer <token>`.
struct UserToken: JWTPayload, Authenticatable {
    static let lifetime: TimeInterval = 7 * 24 * 60 * 60

    /// The user's ID.
    var subject: SubjectClaim
    var expiration: ExpirationClaim

    enum CodingKeys: String, CodingKey {
        case subject = "sub"
        case expiration = "exp"
    }

    init(userID: UUID, issuedAt: Date = Date()) {
        subject = SubjectClaim(value: userID.uuidString)
        expiration = ExpirationClaim(value: issuedAt.addingTimeInterval(Self.lifetime))
    }

    func verify(using algorithm: some JWTAlgorithm) async throws {
        try expiration.verifyNotExpired()
    }

    var userID: UUID {
        get throws {
            guard let id = UUID(uuidString: subject.value) else { throw APIError.signedOut(logDetails: "Token subject isn't a user ID.") }
            return id
        }
    }
}

extension Request {
    /// The logged-in user's ID. Only for routes behind `UserToken.guardMiddleware()`.
    func authenticatedUserID() throws -> UUID {
        try auth.require(UserToken.self).userID
    }
}
