import FantasyCore
import Synchronization
import Testing
import Vapor
import VaporTesting
@testable import App

/// Runs `test` with the app also listening on a free local port, for
/// websocket tests (the in-memory tester can't upgrade connections).
func withLiveServer(_ test: (Application, Int) async throws -> Void) async throws {
    try await withTestApp { app in
        app.http.server.configuration.hostname = "127.0.0.1"
        app.http.server.configuration.port = 0
        try await app.server.start(address: nil)
        let port = try #require(app.http.server.shared.localAddress?.port)
        do {
            try await test(app, port)
        } catch {
            await app.server.shutdown()
            throw error
        }
        await app.server.shutdown()
    }
}

/// A websocket client that records every message it receives.
final class LiveClient: Sendable {
    private let received = Mutex<[LiveMessage]>([])
    private let socket = Mutex<WebSocket?>(nil)
    private let closed = Mutex(false)

    var messages: [LiveMessage] { received.withLock { $0 } }
    var isClosed: Bool { closed.withLock { $0 } }

    static func connect(port: Int, token: String?, on app: Application) async throws -> LiveClient {
        let client = LiveClient()
        var headers = HTTPHeaders()
        if let token { headers.bearerAuthorization = BearerAuthorization(token: token) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        try await WebSocket.connect(to: "ws://127.0.0.1:\(port)/ws", headers: headers, on: app.eventLoopGroup) { ws in
            client.socket.withLock { $0 = ws }
            ws.onClose.whenComplete { _ in client.closed.withLock { $0 = true } }
            ws.onText { _, text in
                if let message = try? decoder.decode(LiveMessage.self, from: Data(text.utf8)) {
                    client.received.withLock { $0.append(message) }
                }
            }
        }
        // The connect call can finish before the upgrade callback runs.
        let deadline = ContinuousClock.now + .seconds(5)
        while client.socket.withLock({ $0 }) == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        return client
    }

    func send(_ request: LiveRequest) async throws {
        let text = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
        try await send(text: text)
    }

    func send(text: String) async throws {
        let ws = try #require(socket.withLock { $0 })
        try await ws.send(text)
    }

    func subscribe(_ channel: LiveChannel) async throws {
        try await send(LiveRequest(action: .subscribe, channel: channel))
    }

    func close() async throws {
        try await socket.withLock { $0 }?.close()
    }

    /// Waits until `condition` holds for the messages received so far.
    @discardableResult
    func wait(timeout: Duration = .seconds(5), until condition: ([LiveMessage]) -> Bool) async throws -> [LiveMessage] {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            let current = messages
            if condition(current) { return current }
            try await Task.sleep(for: .milliseconds(20))
        }
        let current = messages
        #expect(condition(current), "Timed out; received \(current.map(\.event.type))")
        return current
    }

    /// Messages on `channel`, in the order received.
    func updates(on channel: LiveChannel) -> [LiveMessage] {
        messages.filter { $0.channel == channel && $0.sequence != nil && $0.event.type != "subscribed" }
    }
}

@Suite("Live updates over websockets")
struct LiveTests {
    /// A commissioner and three CPU teams with a loaded tournament, not yet drafting.
    func league(_ app: Application, timer: PickTimer = .seconds60) async throws -> (AuthResponse, LeagueResponse) {
        app.draftClock = SimulatedClock(start: Date(timeIntervalSince1970: 1_800_000_000), speed: 0)
        let commish = try await app.signup("commish")
        var settings = LeagueSettings.defaults(teamCount: 4)
        settings.pickTimer = timer
        let league = try await app.createLeague(as: commish, settings: settings)
        try await app.testing().test(.POST, "leagues/\(league.id)/cpu-teams", beforeRequest: { $0.authorize(commish) })
        try await app.startSimulation(as: commish)
        return (commish, league)
    }

    func post(_ app: Application, _ path: String, as auth: AuthResponse, body: (any Content)? = nil) async throws -> DraftResponse? {
        var result: DraftResponse?
        try await app.testing().test(.POST, path, beforeRequest: { req in
            req.authorize(auth)
            if let body { try req.content.encode(body) }
        }) { res in
            #expect(res.status == .ok, "\(res.body.string)")
            result = try? res.content.decode(DraftResponse.self)
        }
        return result
    }

    // MARK: Connecting and subscribing

    /// Waits until the server closes `client`'s connection.
    func waitForClose(_ client: LiveClient, timeout: Duration) async throws {
        let deadline = ContinuousClock.now + timeout
        while !client.isClosed, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("Without a header, a connection that doesn't log in closes after the login window")
    func needsLogin() async throws {
        try await withLiveServer { app, port in
            let client = try await LiveClient.connect(port: port, token: nil, on: app)
            try await waitForClose(client, timeout: LiveController.loginWindow + .seconds(2))
            #expect(client.isClosed)
            #expect(await app.events.connectionCount == 0)
        }
    }

    @Test("A browser logs in with its first message, then subscribes")
    func firstMessageLogin() async throws {
        try await withLiveServer { app, port in
            let auth = try await app.signup("browser")
            let client = try await LiveClient.connect(port: port, token: nil, on: app)
            try await client.send(.authenticate(token: auth.token))
            try await client.subscribe(.tournament)

            let messages = try await client.wait { $0.contains { $0.event == .subscribed(.tournament) } }
            #expect(!messages.contains { if case .error = $0.event { true } else { false } })
            try await Task.sleep(for: LiveController.loginWindow + .milliseconds(500))
            #expect(!client.isClosed)
            try await client.close()
        }
    }

    @Test("Subscribing before logging in gets an error")
    func subscribeBeforeLogin() async throws {
        try await withLiveServer { app, port in
            let client = try await LiveClient.connect(port: port, token: nil, on: app)
            try await client.subscribe(.tournament)

            let messages = try await client.wait { !$0.isEmpty }
            #expect(messages.first?.event == .error(reason: "Sign in before following live updates."))
            try await client.close()
        }
    }

    @Test("A token that doesn't work gets the signed-out message and the connection closes")
    func badTokenMessage() async throws {
        try await withLiveServer { app, port in
            let client = try await LiveClient.connect(port: port, token: nil, on: app)
            try await client.send(.authenticate(token: "not-a-real-token"))

            try await waitForClose(client, timeout: .seconds(2))
            #expect(client.isClosed)
            #expect(client.messages.first?.event == .error(reason: "You've been signed out. Please sign in again."))
        }
    }

    @Test("A header token that doesn't work is refused at connect, as before")
    func badHeaderToken() async throws {
        try await withLiveServer { app, port in
            await #expect(throws: (any Error).self) {
                _ = try await LiveClient.connect(port: port, token: "not-a-real-token", on: app)
            }
        }
    }

    @Test("Subscribing replies with the channel's current sequence; anyone can follow the tournament")
    func subscribeTournament() async throws {
        try await withLiveServer { app, port in
            let auth = try await app.signup("fan")
            let client = try await LiveClient.connect(port: port, token: auth.token, on: app)
            try await client.subscribe(.tournament)
            let messages = try await client.wait { $0.contains { $0.event == .subscribed(.tournament) } }
            #expect(messages.first?.sequence == 0)
            try await client.close()
        }
    }

    @Test("Requests sent right after connecting are handled, in the order sent")
    func requestOrder() async throws {
        try await withLiveServer { app, port in
            let auth = try await app.signup("fan")
            for _ in 0..<5 {
                let client = try await LiveClient.connect(port: port, token: auth.token, on: app)
                try await client.subscribe(.tournament)
                try await client.send(LiveRequest(action: .unsubscribe, channel: .tournament))
                try await client.subscribe(.tournament)
                let replies = try await client.wait { $0.count == 3 }
                #expect(replies.map(\.event) == [.subscribed(.tournament), .unsubscribed(.tournament), .subscribed(.tournament)])
                try await client.close()
            }
        }
    }

    @Test("League channels are members only, and bad requests get an error")
    func leagueMembersOnly() async throws {
        try await withLiveServer { app, port in
            let (commish, league) = try await league(app)
            let outsider = try await app.signup("outsider")

            let theirs = try await LiveClient.connect(port: port, token: outsider.token, on: app)
            try await theirs.subscribe(.league(league.id))
            try await theirs.send(text: "not json")
            let rejected = try await theirs.wait { $0.count(where: { $0.event.type == "error" }) == 2 }
            #expect(!rejected.contains { $0.event.type == "subscribed" })

            let mine = try await LiveClient.connect(port: port, token: commish.token, on: app)
            try await mine.subscribe(.league(league.id))
            try await mine.wait { $0.contains { $0.event == .subscribed(.league(league.id)) } }
            try await theirs.close()
            try await mine.close()
        }
    }

    // MARK: Draft updates

    @Test("Starting the draft pushes draftStarted, each CPU pick, and who's on the clock, in sequence")
    func draftStart() async throws {
        try await withLiveServer { app, port in
            let (commish, league) = try await league(app)
            let client = try await LiveClient.connect(port: port, token: commish.token, on: app)
            try await client.subscribe(.league(league.id))
            try await client.wait { $0.contains { $0.event.type == "subscribed" } }

            let draft = try #require(try await post(app, "leagues/\(league.id)/draft/start", as: commish))
            let channel = LiveChannel.league(league.id)
            try await client.wait { _ in client.updates(on: channel).contains { $0.event.type == "onTheClock" } }
            let updates = client.updates(on: channel)

            #expect(updates.first?.event.type == "draftStarted")
            #expect(updates.compactMap(\.sequence) == Array(1...updates.count))
            let picks = updates.compactMap { message -> DraftPickResponse? in
                if case .pickMade(let pick) = message.event { return pick }
                return nil
            }
            #expect(picks.map(\.slot) == draft.picks.map(\.slot))
            #expect(picks.allSatisfy { $0.isAutoPick && $0.playerName != nil && $0.position != nil })
            #expect(draft.picks.allSatisfy { $0.position != nil })
            guard case .onTheClock(let slot, let deadline) = updates.last?.event else {
                Issue.record("Expected onTheClock last")
                return
            }
            #expect(slot == draft.currentPick)
            #expect(deadline == draft.pickDeadline)
            try await client.close()
        }
    }

    @Test("A person's pick is pushed as it happens, followed by the CPU picks it triggered")
    func humanPick() async throws {
        try await withLiveServer { app, port in
            let (commish, league) = try await league(app)
            let channel = LiveChannel.league(league.id)
            let before = try #require(try await post(app, "leagues/\(league.id)/draft/start", as: commish))
            let client = try await LiveClient.connect(port: port, token: commish.token, on: app)
            try await client.subscribe(channel)
            try await client.wait { $0.contains { $0.event.type == "subscribed" } }

            var available: PlayerListResponse?
            try await app.testing().test(.GET, "leagues/\(league.id)/players?available=true&limit=1", beforeRequest: { $0.authorize(commish) }) { res in
                available = try res.content.decode(PlayerListResponse.self)
            }
            let player = try #require(available?.players.first)
            _ = try await post(app, "leagues/\(league.id)/draft/picks", as: commish, body: MakePickRequest(playerID: player.id))

            let updates = try await client.wait { messages in
                messages.contains { if case .onTheClock = $0.event { true } else { false } }
            }.filter { $0.channel == channel && $0.sequence != nil && $0.event.type != "subscribed" }
            guard case .pickMade(let mine) = updates.first?.event else {
                Issue.record("Expected the person's pick first")
                return
            }
            #expect(mine.playerID == player.id)
            #expect(mine.position == player.position)
            #expect(!mine.isAutoPick)
            #expect(mine.slot == before.currentPick)
            try await client.close()
        }
    }

    @Test("The last pick pushes draftComplete; expired timers push their auto-pick")
    func completeAndTimers() async throws {
        try await withLiveServer { app, port in
            let (commish, league) = try await league(app)
            let channel = LiveChannel.league(league.id)
            let client = try await LiveClient.connect(port: port, token: commish.token, on: app)
            try await client.subscribe(channel)
            try await client.wait { $0.contains { $0.event.type == "subscribed" } }
            _ = try await post(app, "leagues/\(league.id)/draft/start", as: commish)

            // One expired timer.
            let clock = try #require(app.draftClock as? SimulatedClock)
            clock.advance(to: clock.now.addingTimeInterval(61))
            #expect(try await app.drafts.processExpiredPicks(now: clock.now, on: app.db) == 1)
            try await client.wait { messages in
                messages.contains { if case .pickMade(let pick) = $0.event { pick.isAutoPick && pick.slot.teamID == league.teams.first?.id } else { false } }
            }

            // Then the rest of the draft.
            var draft = try await post(app, "leagues/\(league.id)/draft/force-autopick", as: commish)
            while draft?.isComplete == false {
                draft = try await post(app, "leagues/\(league.id)/draft/force-autopick", as: commish)
            }
            let updates = try await client.wait { _ in client.updates(on: channel).last?.event == .draftComplete }
                .filter { $0.channel == channel && $0.sequence != nil && $0.event.type != "subscribed" }
            #expect(updates.count(where: { $0.event.type == "pickMade" }) == 40)
            #expect(updates.compactMap(\.sequence) == Array(1...updates.count))
            try await client.close()
        }
    }

    @Test("Unsubscribing stops updates, and closing removes the connection")
    func unsubscribeAndClose() async throws {
        try await withLiveServer { app, port in
            let (commish, league) = try await league(app)
            let channel = LiveChannel.league(league.id)
            let client = try await LiveClient.connect(port: port, token: commish.token, on: app)
            try await client.subscribe(channel)
            try await client.wait { $0.contains { $0.event.type == "subscribed" } }
            try await client.send(LiveRequest(action: .unsubscribe, channel: channel))
            try await client.wait { messages in messages.contains { $0.event.type == "unsubscribed" } }

            _ = try await post(app, "leagues/\(league.id)/draft/start", as: commish)
            try await Task.sleep(for: .milliseconds(200))
            #expect(client.updates(on: channel).count == 0)

            #expect(await app.events.connectionCount == 1)
            try await client.close()
            let deadline = ContinuousClock.now + .seconds(3)
            while await app.events.connectionCount > 0, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(await app.events.connectionCount == 0)
        }
    }
}
