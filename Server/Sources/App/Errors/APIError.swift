import FantasyCore
import Vapor

/// An error with a message for users and separate details for the logs.
///
/// `reason` and `details` are sent to the client, so keep them plain and
/// friendly. `logDetails` is only written to the server log.
struct APIError: AbortError {
    var status: HTTPResponseStatus
    var reason: String
    var code: String?
    var details: [String] = []
    var logDetails: String?

    /// RULES.md §1–§6 setting checks failed. Users see one message per problem;
    /// the log gets the raw FantasyCore errors.
    static func invalidSettings(_ errors: [LeagueSettingsError]) -> APIError {
        APIError(
            status: .badRequest,
            reason: "Some league settings need fixing.",
            code: APIErrorCode.invalidSettings,
            details: errors.map(\.message),
            logDetails: "LeagueSettingsError: \(errors)"
        )
    }

    /// The login token is missing, expired, or no longer matches an account.
    static func signedOut(logDetails: String? = nil) -> APIError {
        APIError(
            status: .unauthorized,
            reason: "You've been signed out. Please sign in again.",
            logDetails: logDetails
        )
    }

    /// A plain message for an error the server didn't write for users, such
    /// as Vapor's "UserToken not authenticated." or a JSON decoding error.
    /// Chosen by status; the original text goes only to the log.
    static func userFacingReason(for status: HTTPResponseStatus) -> String {
        switch status {
        case .unauthorized:
            "You've been signed out. Please sign in again."
        case .forbidden:
            "You don't have permission to do that."
        case .notFound, .methodNotAllowed:
            "We couldn't find what you were looking for."
        case .payloadTooLarge:
            "That's more than the server can accept at once."
        case _ where status.code >= 500:
            "Something went wrong. Please try again."
        default:
            // Usually the app and server disagree about a request's format.
            "The server couldn't understand that request. Please try again, and update the app if it keeps happening."
        }
    }
}

/// Turns every error into an `APIErrorResponse` and logs it.
///
/// Replaces Vapor's default `ErrorMiddleware`. Only `APIError` reasons are
/// written for users, so they're sent as-is. Other `AbortError`s come from
/// Vapor and its packages (missing login, bad JSON, unknown route), so users
/// get a plain message for the status instead. Anything else is unexpected:
/// users get a generic message. The log always gets the original details.
struct APIErrorMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        do {
            return try await next.respond(to: request)
        } catch {
            return Self.response(for: error, request: request)
        }
    }

    static func response(for error: any Error, request: Request) -> Response {
        let status: HTTPResponseStatus
        let body: APIErrorResponse
        var headers: HTTPHeaders = [:]
        var logged = "\(error)"

        switch error {
        case let apiError as APIError:
            status = apiError.status
            body = APIErrorResponse(reason: apiError.reason, code: apiError.code, details: apiError.details)
            headers = apiError.headers
            logged = [apiError.reason, apiError.logDetails].compactMap { $0 }.joined(separator: " | ")
        case let abort as any AbortError:
            status = abort.status
            body = APIErrorResponse(reason: APIError.userFacingReason(for: abort.status))
            headers = abort.headers
            logged = abort.reason
        default:
            status = .internalServerError
            body = APIErrorResponse(reason: "Something went wrong. Please try again.")
        }

        var metadata: Logger.Metadata = [
            "method": "\(request.method.rawValue)",
            "url": "\(request.url.string)",
            "status": "\(status.code)",
        ]
        if let token = request.auth.get(UserToken.self) {
            metadata["user"] = "\(token.subject.value)"
        }
        let level: Logger.Level = status.code >= 500 ? .error : .warning
        request.logger.log(level: level, "\(logged)", metadata: metadata)

        let response = Response(status: status, headers: headers)
        do {
            try response.content.encode(body, as: .json)
        } catch {
            response.body = .init(string: body.reason)
            response.headers.contentType = .plainText
        }
        return response
    }
}
