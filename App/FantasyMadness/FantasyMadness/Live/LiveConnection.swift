import FantasyCore
import Foundation
import Observation

/// What a screen following a channel hears.
enum LiveUpdate: Equatable {
    /// Something happened; apply it.
    case event(LiveEvent)
    /// Updates may have been missed (just subscribed, reconnected, or a gap in
    /// the sequence). Reload current state over REST.
    case resync
}

/// Decides what to do with each message, using the per-channel sequence
/// numbers (docs/System_Architecture.md §4.4).
nonisolated struct LiveSequenceTracker {
    enum Outcome: Equatable {
        case deliver, resync, ignore
    }

    private var last: [LiveChannel: Int] = [:]

    mutating func accept(_ message: LiveMessage) -> Outcome {
        guard let channel = message.channel, let sequence = message.sequence else { return .ignore }
        if case .subscribed = message.event {
            // Anything before this point is unknown: reload.
            last[channel] = sequence
            return .resync
        }
        guard let previous = last[channel], sequence > previous else { return .ignore }
        last[channel] = sequence
        return sequence == previous + 1 ? .deliver : .resync
    }

    mutating func reset() {
        last = [:]
    }
}

/// The one live update connection for the signed-in user.
///
/// Screens call `updates(for:)` and iterate the stream while they're on
/// screen. The connection opens when the first screen starts listening,
/// subscribes to every channel someone is listening to, reconnects with
/// backoff when it drops, and closes when nobody is listening. Every
/// (re)subscribe sends `.resync`, so screens reload what they may have missed.
@Observable
final class LiveConnection {
    enum Status: Equatable {
        case idle, connecting, connected, waitingToReconnect
    }

    private struct Listener {
        let channel: LiveChannel
        let continuation: AsyncStream<LiveUpdate>.Continuation
    }

    private(set) var status = Status.idle

    private let session: Session
    private let transport: any LiveTransport
    private let retryDelays: [Duration]
    private var listeners: [UUID: Listener] = [:]
    private var socket: (any LiveSocket)?
    private var subscribed: Set<LiveChannel> = []
    private var tracker = LiveSequenceTracker()
    private var runTask: Task<Void, Never>?
    private var isPaused = false

    init(session: Session,
         transport: any LiveTransport = URLSessionLiveTransport(),
         retryDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(15), .seconds(30)]) {
        self.session = session
        self.transport = transport
        self.retryDelays = retryDelays
    }

    /// Live updates for `channel` until the caller stops iterating.
    func updates(for channel: LiveChannel) -> AsyncStream<LiveUpdate> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: LiveUpdate.self)
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.removeListener(id) }
        }
        listeners[id] = Listener(channel: channel, continuation: continuation)
        if status == .connected, !subscribed.contains(channel) {
            Task { await subscribe(to: channel) }
        }
        startIfNeeded()
        return stream
    }

    /// Closes the connection while the app is in the background.
    func pause() {
        isPaused = true
        stop()
    }

    /// Reconnects (and so resyncs) when the app comes back.
    func resume() {
        isPaused = false
        startIfNeeded()
    }

    /// The websocket address for a server: `http://host:port` → `ws://host:port/ws`.
    static func socketURL(for serverURL: URL) -> URL? {
        guard var components = URLComponents(url: serverURL, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = components.scheme?.lowercased() == "https" ? "wss" : "ws"
        components.path = components.path.hasSuffix("/") ? components.path + "ws" : components.path + "/ws"
        return components.url
    }

    // MARK: - The connection

    private var channels: Set<LiveChannel> {
        Set(listeners.values.map(\.channel))
    }

    private func startIfNeeded() {
        guard runTask == nil, !isPaused, !listeners.isEmpty else { return }
        runTask = Task { await run() }
    }

    private func stop() {
        runTask?.cancel()
        runTask = nil
        socket?.close()
        socket = nil
        subscribed = []
        status = .idle
    }

    private func run() async {
        var attempt = 0
        while !Task.isCancelled, !listeners.isEmpty {
            guard let token = session.api.token, let url = Self.socketURL(for: session.serverURL) else { break }
            status = .connecting
            do {
                let socket = try await transport.connect(to: url, token: token)
                // A stopped run must not touch the connection a newer run owns.
                guard !Task.isCancelled else {
                    socket.close()
                    return
                }
                self.socket = socket
                tracker.reset()
                subscribed = []
                for channel in channels {
                    await subscribe(to: channel)
                }
                while !Task.isCancelled {
                    let text = try await socket.receive()
                    attempt = 0
                    status = .connected
                    handle(text)
                }
            } catch {
                // Dropped or refused; try again below.
            }
            guard !Task.isCancelled else { return }
            socket?.close()
            socket = nil
            subscribed = []
            guard !listeners.isEmpty else { break }
            status = .waitingToReconnect
            let delay = retryDelays[min(attempt, retryDelays.count - 1)]
            attempt += 1
            try? await Task.sleep(for: delay)
        }
        guard !Task.isCancelled else { return }
        status = .idle
        runTask = nil
    }

    private func subscribe(to channel: LiveChannel) async {
        guard let socket, !subscribed.contains(channel) else { return }
        subscribed.insert(channel)
        try? await socket.send(Self.encode(LiveRequest(action: .subscribe, channel: channel)))
    }

    private func handle(_ text: String) {
        guard let message = try? JSONCoding.decoder.decode(LiveMessage.self, from: Data(text.utf8)) else { return }
        let outcome = tracker.accept(message)
        guard outcome != .ignore, let channel = message.channel else { return }
        for listener in listeners.values where listener.channel == channel {
            listener.continuation.yield(outcome == .resync ? .resync : .event(message.event))
        }
    }

    private func removeListener(_ id: UUID) {
        guard let removed = listeners.removeValue(forKey: id) else { return }
        if listeners.isEmpty {
            stop()
        } else if !channels.contains(removed.channel), let socket {
            subscribed.remove(removed.channel)
            let text = Self.encode(LiveRequest(action: .unsubscribe, channel: removed.channel))
            Task { try? await socket.send(text) }
        }
    }

    private static func encode(_ request: LiveRequest) -> String {
        (try? JSONCoding.encoder.encode(request)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
