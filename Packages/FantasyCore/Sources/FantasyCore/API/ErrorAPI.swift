import Foundation

/// The body of every error response from the server.
///
/// `reason` and `details` are written for users and safe to show as-is.
/// Technical details stay in the server's logs.
public struct APIErrorResponse: Codable, Sendable, Hashable {
    /// Always true; matches Vapor's error format.
    public var error: Bool
    /// One sentence describing the problem.
    public var reason: String
    /// A stable identifier for the app to branch on, such as
    /// `invalid_settings`. `nil` for errors the app only needs to display.
    public var code: String?
    /// Individual problems to fix, one per line. Empty when there's only `reason`.
    public var details: [String]

    public init(reason: String, code: String? = nil, details: [String] = []) {
        self.error = true
        self.reason = reason
        self.code = code
        self.details = details
    }
}

/// Error codes the server can send in `APIErrorResponse.code`.
public enum APIErrorCode {
    public static let invalidSettings = "invalid_settings"
    public static let invalidInvite = "invalid_invite"
}
