import FantasyCore
import Foundation
import Synchronization
import Testing
@testable import FantasyMadness

@MainActor
@Suite("Draft room")
struct DraftRoomModelTests {
    /// Four teams; the signed-in user drafts second.
    struct Fixture {
        let league: LeagueResponse
        let teams: [TeamResponse]
        var mine: TeamResponse { teams[1] }

        init(status: LeagueStatus = .drafting) {
            let mine = TeamResponse(id: UUID(), name: "Mine", ownerUserID: ServerJSON.userID, draftPosition: 2)
            teams = [
                TeamResponse(id: UUID(), name: "CPU 1", ownerUserID: nil, draftPosition: 1),
                mine,
                TeamResponse(id: UUID(), name: "CPU 2", ownerUserID: nil, draftPosition: 3),
                TeamResponse(id: UUID(), name: "CPU 3", ownerUserID: nil, draftPosition: 4),
            ]
            league = LeagueResponse(id: UUID(), name: "Test", status: status, commissionerUserID: ServerJSON.userID,
                                    settings: .defaults(teamCount: 4), teams: teams, inviteCode: nil)
        }

        func slot(_ overall: Int) -> DraftSlot {
            // Snake order for 4 teams: 1 2 3 4 | 4 3 2 1 | ...
            let round = (overall - 1) / 4 + 1
            let index = (overall - 1) % 4
            let team = round.isMultiple(of: 2) ? teams[3 - index] : teams[index]
            return DraftSlot(round: round, pickInRound: index + 1, overall: overall, teamID: team.id)
        }

        func draft(picks: Int, deadline: Date? = nil) -> DraftResponse {
            DraftResponse(
                status: .drafting, teams: teams, rounds: 10,
                picks: (1...max(picks, 1)).prefix(picks).map { DraftPickResponse(slot: slot($0), playerID: UUID(), playerName: "Player \($0)", isAutoPick: true, pickedAt: Date()) },
                currentPick: slot(picks + 1), pickDeadline: deadline, isComplete: false
            )
        }
    }

    func players(_ count: Int) -> [PlayerSummary] {
        (0..<count).map { SampleData.player("Player \($0)", .center, school: "State", seed: 4, points: 10, projected: Decimal(100 - $0)) }
    }

    func model(_ fixture: Fixture, _ server: StubServer, _ fake: FakeLiveServer) async throws -> DraftRoomModel {
        let session = try await signedInSession(server)
        let leagues = LeagueStore(session: session, defaults: UserDefaults(suiteName: "draft-\(UUID().uuidString)") ?? .standard)
        let live = LiveConnection(session: session, transport: fake, retryDelays: [.milliseconds(20)])
        return DraftRoomModel(league: fixture.league, session: session, live: live, leagues: leagues)
    }

    @Test("Snake order, who's up next, and how far away the user's pick is")
    func order() async throws {
        let fixture = Fixture()
        let draft = fixture.draft(picks: 2)
        let server = StubServer()
        let loaded = try await model(fixture, server, FakeLiveServer())
        #expect(loaded.order.isEmpty)
        server.reply { _ in .json(200, ServerJSON.encode(draft)) }
        await loaded.reload()

        #expect(loaded.order.count == 40)
        #expect(loaded.order.prefix(8).map(\.teamID) == fixture.teams.map(\.id) + fixture.teams.reversed().map(\.id))
        #expect(loaded.isMyTurn == false)
        #expect(loaded.picksUntilMyTurn == 4)  // pick 3 now; picks 4, 5, 6 then 7 is mine
        #expect(loaded.upcoming.first?.overall == 4)
        #expect(loaded.teamName(fixture.mine.id) == "Mine")
    }

    @Test("Live picks update the board and the available players; on-the-clock moves the turn")
    func liveUpdates() async throws {
        let fixture = Fixture()
        let available = players(30)
        let draft = fixture.draft(picks: 0)
        let server = StubServer()
        let fake = FakeLiveServer()
        let model = try await model(fixture, server, fake)
        server.reply { request in
            request.url?.path().hasSuffix("/players") == true ? .json(200, ServerJSON.encode(PlayerListResponse(total: 30, players: available)))
                : .json(200, ServerJSON.encode(draft))
        }
        let run = Task { await model.run() }
        defer { run.cancel() }

        #expect(await eventually { model.draft != nil && model.players.count == 30 })
        let players = model.players
        let channel = LiveChannel.league(fixture.league.id)
        #expect(await eventually { fake.latest != nil })
        let socket = try #require(fake.latest)
        socket.confirmSubscribe(channel, at: 3)
        // Whole seconds: ISO 8601 dates carry no fractions.
        let deadline = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + 60).rounded(.down))
        socket.push(.pickMade(DraftPickResponse(slot: fixture.slot(1), playerID: players[0].id, playerName: players[0].name, isAutoPick: true, pickedAt: Date())),
                    on: channel, sequence: 4)
        socket.push(.onTheClock(fixture.slot(2), deadline: deadline), on: channel, sequence: 5)

        #expect(await eventually { model.draft?.currentPick?.overall == 2 })
        #expect(model.draft?.picks.map(\.playerName) == [players[0].name])
        #expect(model.players.contains { $0.id == players[0].id } == false)
        #expect(model.isMyTurn)
        #expect(model.picksUntilMyTurn == 0)
        #expect(model.draft?.pickDeadline == deadline)
    }

    @Test("The player list asks for players who fit the user's roster; filters shrink to the open positions")
    func fitsRoster() async throws {
        let fixture = Fixture()
        let open = Mutex<[Position]?>(nil)
        let available = players(5)
        let server = StubServer()
        let model = try await model(fixture, server, FakeLiveServer())
        server.reply { request in
            request.url?.path().hasSuffix("/players") == true
                ? .json(200, ServerJSON.encode(PlayerListResponse(total: 5, players: available, openPositions: open.withLock { $0 })))
                : .json(200, ServerJSON.encode(fixture.draft(picks: 0)))
        }
        await model.reload()
        let request = try #require(server.received.last { $0.url?.path().hasSuffix("/players") == true })
        let items = URLComponents(url: try #require(request.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.contains(URLQueryItem(name: "fitsTeam", value: fixture.mine.id.uuidString)))
        #expect(model.openPositions == nil)
        #expect(model.filterPositions == [.pointGuard, .shootingGuard, .smallForward, .powerForward, .center])

        // The bench fills up with no center: only C is left, and a PG filter clears.
        model.query.position = .pointGuard
        open.withLock { $0 = [.center] }
        await model.loadPlayers()
        #expect(model.openPositions == [.center])
        #expect(model.filterPositions == [.center])
        #expect(model.query.position == nil)
    }

    @Test("Picking sends the player and shows the server's answer; a refused pick reloads")
    func pick() async throws {
        let fixture = Fixture()
        let available = players(20)
        let after = fixture.draft(picks: 2)
        let refuse = Mutex(false)
        let server = StubServer()
        let model = try await model(fixture, server, FakeLiveServer())
        server.reply { request in
            let path = request.url?.path() ?? ""
            if path.hasSuffix("/players") { return .json(200, ServerJSON.encode(PlayerListResponse(total: 20, players: available))) }
            if path.hasSuffix("/picks") {
                return refuse.withLock { $0 }
                    ? .json(409, ServerJSON.error("It's not your turn.", code: APIErrorCode.draftRejected))
                    : .json(200, ServerJSON.encode(after))
            }
            return .json(200, ServerJSON.encode(fixture.draft(picks: 1)))
        }
        await model.reload()
        #expect(model.isMyTurn)

        await model.pick(available[0])
        #expect(model.draft?.picks.count == 2)
        let body = try #require(server.received.last { $0.url?.path().hasSuffix("/picks") == true }?.httpBody)
        #expect(try JSONCoding.decoder.decode(MakePickRequest.self, from: body).playerID == available[0].id)
        #expect(model.problem == nil)

        refuse.withLock { $0 = true }
        let draftLoads = server.received.count { $0.url?.path().hasSuffix("/draft") == true }
        await model.pick(available[1])
        #expect(model.problem == "It's not your turn.")
        #expect(server.received.count { $0.url?.path().hasSuffix("/draft") == true } == draftLoads + 1)
    }

    @Test("Draft complete reloads the league so the tabs move on")
    func complete() async throws {
        let fixture = Fixture()
        var active = fixture.league
        active.status = .active
        let finished = active
        let server = StubServer()
        let model = try await model(fixture, server, FakeLiveServer())
        server.reply { request in
            request.url?.path() == "/leagues/\(fixture.league.id)" ? .json(200, ServerJSON.encode(finished)) : .json(200, ServerJSON.encode(fixture.draft(picks: 39)))
        }
        await model.reload()
        await model.apply(.draftComplete)
        #expect(model.draft?.isComplete == true)
        #expect(model.draft?.currentPick == nil)
        #expect(server.received.last?.url?.path() == "/leagues/\(fixture.league.id)")
    }

    @Test("The player list asks for available players with the filters")
    func playerQuery() async throws {
        let fixture = Fixture()
        let server = StubServer()
        let model = try await model(fixture, server, FakeLiveServer())
        server.reply { _ in .json(200, ServerJSON.encode(PlayerListResponse(total: 0, players: []))) }
        model.query.position = .center
        model.query.search = " duke "
        await model.loadPlayers()
        let query = try #require(server.received.last?.url?.query())
        #expect(query.contains("available=true"))
        #expect(query.contains("position=C"))
        #expect(query.contains("search=duke"))
    }
}
