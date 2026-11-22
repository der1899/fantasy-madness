import FantasyCore
import Fluent
import Synchronization
import Vapor

/// Live update connections and what each one is subscribed to
/// (docs/System_Architecture.md §4.4).
///
/// Everything here lives in this server's memory, so it works with one server
/// instance; more would need a shared message service (docs/Future_Ideas.md).
/// Delivery is best effort: nothing is stored or replayed. Each channel's
/// sequence number counts up so the app can spot a gap and refetch over REST.
actor EventHub {
    private struct Connection {
        let socket: WebSocket
        let userID: UUID
        var channels: Set<LiveChannel> = []
    }

    private var connections: [UUID: Connection] = [:]
    private var sequences: [LiveChannel: Int] = [:]
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    var connectionCount: Int { connections.count }

    func add(_ socket: WebSocket, userID: UUID) -> UUID {
        let id = UUID()
        connections[id] = Connection(socket: socket, userID: userID)
        return id
    }

    func remove(_ id: UUID) {
        connections[id] = nil
    }

    func userID(of id: UUID) -> UUID? {
        connections[id]?.userID
    }

    /// Replies with `subscribed`, carrying the channel's current sequence so
    /// the app knows where it starts.
    func subscribe(_ id: UUID, to channel: LiveChannel) async {
        guard connections[id] != nil else { return }
        connections[id]?.channels.insert(channel)
        await send(LiveMessage(channel: channel, sequence: sequences[channel] ?? 0, event: .subscribed(channel)), to: id)
    }

    func unsubscribe(_ id: UUID, from channel: LiveChannel) async {
        connections[id]?.channels.remove(channel)
        await send(LiveMessage(channel: channel, sequence: nil, event: .unsubscribed(channel)), to: id)
    }

    func reject(_ id: UUID, reason: String) async {
        await send(LiveMessage(channel: nil, sequence: nil, event: .error(reason: reason)), to: id)
    }

    /// Sends `event` to every connection subscribed to `channel`.
    func publish(_ event: LiveEvent, to channel: LiveChannel) async {
        let sequence = (sequences[channel] ?? 0) + 1
        sequences[channel] = sequence
        guard let text = encode(LiveMessage(channel: channel, sequence: sequence, event: event)) else { return }
        for connection in connections.values where connection.channels.contains(channel) {
            try? await connection.socket.send(text)
        }
    }

    func publish(_ events: [LiveEvent], to channel: LiveChannel) async {
        for event in events { await publish(event, to: channel) }
    }

    private func send(_ message: LiveMessage, to id: UUID) async {
        guard let socket = connections[id]?.socket, let text = encode(message) else { return }
        try? await socket.send(text)
    }

    private func encode(_ message: LiveMessage) -> String? {
        (try? encoder.encode(message)).map { String(decoding: $0, as: UTF8.self) }
    }
}

/// `GET /ws`: the live update connection (docs/System_Architecture.md §4.4–4.5).
///
/// Logging in: a valid `Authorization: Bearer <token>` header logs in at
/// connect (the iOS app). A client that can't send headers on a websocket
/// (a web browser) sends `{"action": "authenticate", "token": "…"}` first,
/// within `loginWindow`, or the connection closes. Tokens in the URL aren't
/// accepted, since URLs end up in logs.
///
/// Then send `{"action": "subscribe" | "unsubscribe", "channel": "league:<id>" | "tournament"}`.
/// League channels are members only.
struct LiveController: RouteCollection {
    static let loginWindow: Duration = .seconds(5)

    func boot(routes: any RoutesBuilder) throws {
        // The non-async handler runs during the upgrade, before any message
        // is read, so the app's first request can't arrive before `onText`
        // is set.
        routes.webSocket("ws") { req, socket in
            Self.connected(req, socket)
        }
    }

    private static func connected(_ req: Request, _ socket: WebSocket) {
        socket.pingInterval = .seconds(30)
        // From the header, when there is one; `nil` until the first message
        // logs in otherwise.
        // A header token that doesn't verify never gets here: the route's
        // authenticator refuses the upgrade with a 401.
        let headerUserID = try? req.authenticatedUserID()
        let loggedIn = Mutex(headerUserID != nil)

        // One task handles this connection's messages in the order they
        // arrived, then removes the connection once it closes.
        let (requests, continuation) = AsyncStream.makeStream(of: String.self)
        socket.onText { _, text in continuation.yield(text) }
        socket.onClose.whenComplete { _ in continuation.finish() }

        let app = req.application
        if headerUserID == nil {
            Task {
                try? await Task.sleep(for: loginWindow)
                if !loggedIn.withLock({ $0 }) {
                    try? await socket.close(code: .policyViolation)
                }
            }
        }
        Task {
            let hub = app.events
            var connection: (id: UUID, userID: UUID)?
            if let headerUserID {
                connection = (await hub.add(socket, userID: headerUserID), headerUserID)
            }
            for await text in requests {
                guard let request = try? JSONDecoder().decode(LiveRequest.self, from: Data(text.utf8)) else {
                    try? await socket.send(errorText("Live updates couldn't start. Try reloading the page or reopening the app."))
                    continue
                }
                if request.action == .authenticate {
                    guard connection == nil else { continue }
                    guard let token = request.token,
                          let userID = try? await app.jwt.keys.verify(token, as: UserToken.self).userID
                    else {
                        try? await socket.send(errorText(APIError.userFacingReason(for: .unauthorized)))
                        try? await socket.close(code: .policyViolation)
                        break
                    }
                    loggedIn.withLock { $0 = true }
                    connection = (await hub.add(socket, userID: userID), userID)
                    continue
                }
                guard let connection else {
                    try? await socket.send(errorText("Sign in before following live updates."))
                    continue
                }
                await handle(request, connection: connection.id, userID: connection.userID, hub: hub, db: app.db)
            }
            if let connection {
                await hub.remove(connection.id)
            }
        }
    }

    private static func handle(_ request: LiveRequest, connection id: UUID, userID: UUID, hub: EventHub, db: any Database) async {
        guard let channel = request.channel else {
            await hub.reject(id, reason: "Live updates couldn't start. Try reloading the page or reopening the app.")
            return
        }
        switch request.action {
        case .authenticate:
            return
        case .unsubscribe:
            await hub.unsubscribe(id, from: channel)
        case .subscribe:
            if case .league(let leagueID) = channel {
                let isMember = (try? await LeagueController.loadLeague(leagueID, forMember: userID, on: db)) != nil
                guard isMember else {
                    await hub.reject(id, reason: "League not found.")
                    return
                }
            }
            await hub.subscribe(id, to: channel)
        }
    }

    /// An `error` message for a connection that isn't in the hub yet.
    private static func errorText(_ reason: String) -> String {
        let message = LiveMessage(channel: nil, sequence: nil, event: .error(reason: reason))
        return (try? JSONEncoder().encode(message)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

extension Application {
    private struct EventHubKey: StorageKey {
        typealias Value = EventHub
    }

    var events: EventHub {
        if let existing = storage[EventHubKey.self] { return existing }
        let hub = EventHub()
        storage[EventHubKey.self] = hub
        return hub
    }
}
