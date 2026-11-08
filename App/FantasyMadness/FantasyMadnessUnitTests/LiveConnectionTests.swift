import FantasyCore
import Foundation
import Testing
@testable import FantasyMadness

@Suite("Live sequence numbers")
struct LiveSequenceTrackerTests {
    let channel = LiveChannel.tournament

    @Test("Subscribing resyncs; the next number delivers; a gap resyncs; old numbers are ignored")
    func sequences() {
        var tracker = LiveSequenceTracker()
        #expect(tracker.accept(LiveMessage(channel: channel, sequence: 1, event: .standingsChanged)) == .ignore)
        #expect(tracker.accept(LiveMessage(channel: channel, sequence: 5, event: .subscribed(channel))) == .resync)
        #expect(tracker.accept(LiveMessage(channel: channel, sequence: 6, event: .standingsChanged)) == .deliver)
        #expect(tracker.accept(LiveMessage(channel: channel, sequence: 6, event: .standingsChanged)) == .ignore)
        #expect(tracker.accept(LiveMessage(channel: channel, sequence: 9, event: .standingsChanged)) == .resync)
        #expect(tracker.accept(LiveMessage(channel: channel, sequence: 10, event: .standingsChanged)) == .deliver)
        #expect(tracker.accept(LiveMessage(channel: nil, sequence: nil, event: .error(reason: "Nope"))) == .ignore)
        tracker.reset()
        #expect(tracker.accept(LiveMessage(channel: channel, sequence: 11, event: .standingsChanged)) == .ignore)
    }

    @Test("Each channel counts on its own")
    func perChannel() {
        var tracker = LiveSequenceTracker()
        let league = LiveChannel.league(UUID())
        _ = tracker.accept(LiveMessage(channel: channel, sequence: 3, event: .subscribed(channel)))
        _ = tracker.accept(LiveMessage(channel: league, sequence: 40, event: .subscribed(league)))
        #expect(tracker.accept(LiveMessage(channel: league, sequence: 41, event: .draftComplete)) == .deliver)
        #expect(tracker.accept(LiveMessage(channel: channel, sequence: 4, event: .standingsChanged)) == .deliver)
    }
}

@MainActor
@Suite("Live connection")
struct LiveConnectionTests {
    final class Recorder {
        var updates: [LiveUpdate] = []
    }

    /// Listens to `channel` in the background, recording every update.
    func listen(_ live: LiveConnection, to channel: LiveChannel) -> (Recorder, Task<Void, Never>) {
        let recorder = Recorder()
        let stream = live.updates(for: channel)
        let task = Task { for await update in stream { recorder.updates.append(update) } }
        return (recorder, task)
    }

    func connection(_ server: StubServer, _ fake: FakeLiveServer) async throws -> LiveConnection {
        LiveConnection(session: try await signedInSession(server), transport: fake, retryDelays: [.milliseconds(20)])
    }

    @Test("The websocket address comes from the server address")
    func socketURL() {
        #expect(LiveConnection.socketURL(for: URL(string: "http://localhost:8080")!)?.absoluteString == "ws://localhost:8080/ws")
        #expect(LiveConnection.socketURL(for: URL(string: "https://example.com/")!)?.absoluteString == "wss://example.com/ws")
    }

    @Test("Listening connects with the login token and subscribes; updates arrive in order")
    func listenAndDeliver() async throws {
        let fake = FakeLiveServer()
        let live = try await connection(StubServer(), fake)
        let channel = LiveChannel.league(UUID())
        let (recorder, task) = listen(live, to: channel)
        defer { task.cancel() }

        #expect(await eventually { fake.latest?.requests == [LiveRequest(action: .subscribe, channel: channel)] })
        #expect(fake.connections.first?.token == "token-123")
        #expect(fake.connections.first?.url.path() == "/ws")

        let socket = try #require(fake.latest)
        socket.confirmSubscribe(channel, at: 7)
        socket.push(.draftComplete, on: channel, sequence: 8)
        socket.push(.standingsChanged, on: .tournament, sequence: 1)  // not listening
        socket.push(.leagueReset, on: channel, sequence: 10)  // 9 was missed
        #expect(await eventually { recorder.updates.count == 3 })
        #expect(recorder.updates == [.resync, .event(.draftComplete), .resync])
        #expect(live.status == .connected)
    }

    @Test("A second channel subscribes on the open connection; leaving unsubscribes; the last listener closes it")
    func listenersComeAndGo() async throws {
        let fake = FakeLiveServer()
        let live = try await connection(StubServer(), fake)
        let league = LiveChannel.league(UUID())
        let (_, first) = listen(live, to: league)
        #expect(await eventually { fake.latest != nil })
        let socket = try #require(fake.latest)
        socket.confirmSubscribe(league, at: 0)
        #expect(await eventually { live.status == .connected })

        let (_, second) = listen(live, to: .tournament)
        #expect(await eventually { socket.requests.count == 2 })
        #expect(socket.requests.last == LiveRequest(action: .subscribe, channel: .tournament))

        second.cancel()
        #expect(await eventually { socket.requests.last == LiveRequest(action: .unsubscribe, channel: .tournament) })

        first.cancel()
        #expect(await eventually { socket.isClosed && live.status == .idle })
        #expect(fake.sockets.count == 1)
    }

    @Test("A dropped connection reconnects, resubscribes, and resyncs")
    func reconnect() async throws {
        let fake = FakeLiveServer()
        let live = try await connection(StubServer(), fake)
        let channel = LiveChannel.tournament
        let (recorder, task) = listen(live, to: channel)
        defer { task.cancel() }

        #expect(await eventually { fake.latest != nil })
        fake.latest?.confirmSubscribe(channel, at: 2)
        #expect(await eventually { recorder.updates == [.resync] })

        fake.latest?.drop()
        #expect(await eventually { fake.sockets.count == 2 })
        let second = try #require(fake.latest)
        #expect(await eventually { second.requests == [LiveRequest(action: .subscribe, channel: channel)] })
        second.confirmSubscribe(channel, at: 9)
        second.push(.standingsChanged, on: channel, sequence: 10)
        #expect(await eventually { recorder.updates == [.resync, .resync, .event(.standingsChanged)] })
    }

    @Test("Pausing closes the connection; resuming reconnects")
    func pauseAndResume() async throws {
        let fake = FakeLiveServer()
        let live = try await connection(StubServer(), fake)
        let (_, task) = listen(live, to: .tournament)
        defer { task.cancel() }
        #expect(await eventually { fake.latest != nil })

        live.pause()
        #expect(fake.latest?.isClosed == true)
        #expect(live.status == .idle)
        try await Task.sleep(for: .milliseconds(60))
        #expect(fake.sockets.count == 1)

        live.resume()
        #expect(await eventually { fake.sockets.count == 2 })
    }
}
