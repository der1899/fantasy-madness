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
}

/// Turns every error into an `APIErrorResponse` and logs it.
///
/// Replaces Vapor's default `ErrorMiddleware`. Errors that aren't `AbortError`s
/// are unexpected, so users get a generic message and the log gets everything.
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
            body = APIErrorResponse(reason: abort.reason)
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
