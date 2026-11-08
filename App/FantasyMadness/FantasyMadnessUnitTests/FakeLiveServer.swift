import FantasyCore
import Foundation
import Synchronization
@testable import FantasyMadness

/// Stands in for the server's websocket in tests. Each `connect` makes a new
/// `FakeSocket`; tests push messages into it and read what the app sent.
final class FakeLiveServer: LiveTransport, Sendable {
    private struct State {
        var sockets: [FakeSocket] = []
        var connections: [(url: URL, token: String)] = []
    }

    private let state = Mutex(State())

    var sockets: [FakeSocket] { state.withLock { $0.sockets } }
    var connections: [(url: URL, token: String)] { state.withLock { $0.connections } }
    var latest: FakeSocket? { sockets.last }

    func connect(to url: URL, token: String) async throws -> any LiveSocket {
        let socket = FakeSocket()
        state.withLock {
            $0.connections.append((url, token))
            $0.sockets.append(socket)
        }
        return socket
    }
}

final class FakeSocket: LiveSocket, @unchecked Sendable {
    private let stream: AsyncThrowingStream<String, any Error>
    private let continuation: AsyncThrowingStream<String, any Error>.Continuation
    // Only the connection's single receive loop uses the iterator.
    private var iterator: AsyncThrowingStream<String, any Error>.AsyncIterator
    private let sent = Mutex<[String]>([])
    private let closed = Mutex(false)

    init() {
        (stream, continuation) = AsyncThrowingStream.makeStream()
        iterator = stream.makeAsyncIterator()
    }

    var isClosed: Bool { closed.withLock { $0 } }

    /// What the app asked for, in order.
    var requests: [LiveRequest] {
        sent.withLock { $0 }.compactMap { try? JSONCoding.decoder.decode(LiveRequest.self, from: Data($0.utf8)) }
    }

    func send(_ text: String) async throws {
        sent.withLock { $0.append(text) }
    }

    func receive() async throws -> String {
        guard let text = try await iterator.next() else { throw URLError(.networkConnectionLost) }
        return text
    }

    func close() {
        closed.withLock { $0 = true }
        continuation.finish()
    }

    // MARK: - The server's side

    func push(_ message: LiveMessage) {
        let text = (try? JSONCoding.encoder.encode(message)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        continuation.yield(text)
    }

    func push(_ event: LiveEvent, on channel: LiveChannel, sequence: Int) {
        push(LiveMessage(channel: channel, sequence: sequence, event: event))
    }

    /// Replies to a subscribe the way the server does.
    func confirmSubscribe(_ channel: LiveChannel, at sequence: Int) {
        push(LiveMessage(channel: channel, sequence: sequence, event: .subscribed(channel)))
    }

    /// The connection drops.
    func drop() {
        continuation.finish(throwing: URLError(.networkConnectionLost))
    }
}

/// Waits up to `timeout` for `condition`, checking between suspensions.
@MainActor
func eventually(timeout: Duration = .seconds(2), _ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

/// A signed-in session talking to `server`.
@MainActor
func signedInSession(_ server: StubServer) async throws -> Session {
    let defaults = UserDefaults(suiteName: "tests-\(UUID().uuidString)") ?? .standard
    defaults.set(server.baseURL.absoluteString, forKey: "serverURL")
    let session = Session(tokens: InMemoryTokenStore(token: "token-123"), defaults: defaults, urlSession: StubServer.urlSession)
    server.reply { request in request.url?.path() == "/me" ? .json(200, ServerJSON.user()) : nil }
    await session.restore()
    guard session.user != nil else { throw URLError(.userAuthenticationRequired) }
    return session
}
