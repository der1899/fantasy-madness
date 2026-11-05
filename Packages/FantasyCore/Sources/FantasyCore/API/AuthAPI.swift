import Foundation

/// Request and response bodies for `/auth`. Shared by the server and the app.

public struct SignupRequest: Codable, Sendable, Hashable {
    public var username: String
    public var password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }

    /// 3–30 letters, numbers, or underscores. Usernames are stored lowercased,
    /// so "Eddie" and "eddie" are the same account.
    public static let usernameLengthRange = 3...30
    public static let minimumPasswordLength = 8
}

public struct LoginRequest: Codable, Sendable, Hashable {
    public var username: String
    public var password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

public struct UserResponse: Codable, Sendable, Hashable {
    public var id: UUID
    public var username: String

    public init(id: UUID, username: String) {
        self.id = id
        self.username = username
    }
}

/// Returned by signup and login. Send `token` as `Authorization: Bearer <token>`.
public struct AuthResponse: Codable, Sendable, Hashable {
    public var token: String
    public var expiresAt: Date
    public var user: UserResponse

    public init(token: String, expiresAt: Date, user: UserResponse) {
        self.token = token
        self.expiresAt = expiresAt
        self.user = user
    }
}
