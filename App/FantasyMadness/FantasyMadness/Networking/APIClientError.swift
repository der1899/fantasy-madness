import FantasyCore
import Foundation

/// Why a call to the server failed, with a message ready to show.
nonisolated enum APIClientError: Error, Equatable, Sendable {
    /// The server answered with an error (docs/System_Architecture.md §4.3.1).
    case server(status: Int, APIErrorResponse)
    /// 401: not logged in, or the login token has expired.
    case unauthorized(reason: String)
    /// The server couldn't be reached at all.
    case unreachable(server: String)
    /// The server answered with something the app couldn't read.
    case invalidResponse
    /// The app couldn't build the request.
    case invalidRequest

    /// What to show the user.
    var message: String {
        switch self {
        case .server(_, let response):
            ([response.reason] + response.details).joined(separator: "\n")
        case .unauthorized(let reason):
            reason
        case .unreachable(let server):
            "Can't reach the server at \(server). Check that it's running and the server address is right."
        case .invalidResponse:
            "The server sent a response the app couldn't read."
        case .invalidRequest:
            "Something went wrong preparing that request."
        }
    }

    /// The server's error code (`APIErrorCode`), for branching on specific errors.
    var code: String? {
        if case .server(_, let response) = self { return response.code }
        return nil
    }
}
