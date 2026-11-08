import FantasyCore
import Foundation

/// JSON settings matching the server: ISO 8601 dates, as Vapor sends them.
nonisolated enum JSONCoding {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

/// Sends REST calls to the server. Holds no state of its own: `Session`
/// makes a new one whenever the server address or login token changes.
nonisolated struct APIClient: Sendable {
    let baseURL: URL
    let token: String?
    let urlSession: URLSession

    init(baseURL: URL, token: String?, urlSession: URLSession = .shared) {
        self.baseURL = baseURL
        self.token = token
        self.urlSession = urlSession
    }

    func send<Response>(_ endpoint: Endpoint<Response>) async throws(APIClientError) -> Response {
        let (data, response) = try await perform(endpoint)
        guard let http = response as? HTTPURLResponse else { throw .invalidResponse }

        guard (200..<300).contains(http.statusCode) else {
            let body = try? JSONCoding.decoder.decode(APIErrorResponse.self, from: data)
            if http.statusCode == 401 {
                throw .unauthorized(reason: body?.reason ?? "Please sign in again.")
            }
            throw .server(status: http.statusCode, body ?? APIErrorResponse(reason: "The server had a problem (\(http.statusCode)). Try again."))
        }

        if Response.self == NoContent.self, let empty = NoContent() as? Response {
            return empty
        }
        do {
            return try JSONCoding.decoder.decode(Response.self, from: data)
        } catch {
            throw .invalidResponse
        }
    }

    /// Whether anything answers at `baseURL`. Any HTTP response counts, even
    /// an error: it means the server is running.
    func checkConnection() async -> Bool {
        do {
            _ = try await perform(Endpoint<NoContent>(.get, "tournament"))
            return true
        } catch {
            return false
        }
    }

    private func perform<Response>(_ endpoint: Endpoint<Response>) async throws(APIClientError) -> (Data, URLResponse) {
        guard var components = URLComponents(url: baseURL.appending(path: endpoint.path), resolvingAgainstBaseURL: false) else {
            throw .invalidRequest
        }
        if !endpoint.query.isEmpty { components.queryItems = endpoint.query }
        guard let url = components.url else { throw .invalidRequest }

        var request = URLRequest(url: url)
        request.httpMethod = endpoint.method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body = endpoint.body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        do {
            return try await urlSession.data(for: request)
        } catch {
            throw .unreachable(server: baseURL.absoluteString)
        }
    }
}
