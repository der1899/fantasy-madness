import Foundation

/// An open websocket. Behind a protocol so tests can stand in for the server.
nonisolated protocol LiveSocket: Sendable {
    func send(_ text: String) async throws
    /// The next text message. Throws once the connection is closed or fails.
    func receive() async throws -> String
    func close()
}

/// Opens websockets to `GET /ws` (docs/System_Architecture.md §4.4).
nonisolated protocol LiveTransport: Sendable {
    func connect(to url: URL, token: String) async throws -> any LiveSocket
}

/// The real transport: `URLSessionWebSocketTask`, logging in with the usual
/// `Authorization` header (tokens never go in the URL, §4.5).
nonisolated struct URLSessionLiveTransport: LiveTransport {
    var urlSession: URLSession = .shared

    func connect(to url: URL, token: String) async throws -> any LiveSocket {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let task = urlSession.webSocketTask(with: request)
        task.resume()
        return URLSessionLiveSocket(task: task)
    }
}

nonisolated final class URLSessionLiveSocket: LiveSocket {
    private let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) {
        self.task = task
    }

    func send(_ text: String) async throws {
        try await task.send(.string(text))
    }

    func receive() async throws -> String {
        switch try await task.receive() {
        case .string(let text): return text
        case .data(let data): return String(decoding: data, as: UTF8.self)
        @unknown default: return ""
        }
    }

    func close() {
        task.cancel(with: .goingAway, reason: nil)
    }
}
