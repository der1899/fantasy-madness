import FantasyCore
import Foundation
import Synchronization
import Testing
@testable import FantasyMadness

@MainActor
@Suite("Team, players, and waivers")
struct RosterModelTests {
    struct Fixture {
        let league: LeagueResponse
        var mine: TeamResponse { league.teams[0] }
        var other: TeamResponse { league.teams[1] }

        init(status: LeagueStatus = .active) {
            league = LeagueResponse(
                id: UUID(), name: "Test", status: status, commissionerUserID: ServerJSON.userID, settings: .defaults(teamCount: 2),
                teams: [TeamResponse(id: UUID(), name: "Mine", ownerUserID: ServerJSON.userID, draftPosition: 1),
                        TeamResponse(id: UUID(), name: "CPU 1", ownerUserID: nil, draftPosition: 2)],
                inviteCode: nil
            )
        }

        func team(openSpots: Int = 0) -> TeamDetailResponse {
            var team = SampleData.team(id: mine.id)
            team.openSpots = openSpots
            return team
        }
    }

    func environment(_ fixture: Fixture, _ server: StubServer, _ fake: FakeLiveServer = FakeLiveServer()) async throws -> (Session, LiveConnection, LeagueStore) {
        let session = try await signedInSession(server)
        let live = LiveConnection(session: session, transport: fake, retryDelays: [.milliseconds(20)])
        let leagues = LeagueStore(session: session, defaults: UserDefaults(suiteName: "roster-\(UUID().uuidString)") ?? .standard)
        return (session, live, leagues)
    }

    func body<T: Decodable>(_ type: T.Type, of request: URLRequest?) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: try #require(request?.httpBody))
    }

    // MARK: Team

    /// The team for its own route, and its rounds for `/rounds`.
    nonisolated func teamOrRounds(_ request: URLRequest, _ team: TeamDetailResponse, rounds: [TeamRoundResponse] = []) -> StubServer.Reply {
        request.url?.path().hasSuffix("/rounds") == true
            ? .json(200, ServerJSON.encode(TeamRoundsResponse(rounds: rounds)))
            : .json(200, ServerJSON.encode(team))
    }

    @Test("Loading a team also loads its points and lineup by round")
    func teamRounds() async throws {
        let fixture = Fixture()
        let server = StubServer()
        let (session, live, leagues) = try await environment(fixture, server)
        let team = fixture.team()
        let rounds = SampleData.rounds(for: team)
        server.reply { request in teamOrRounds(request, team, rounds: rounds) }
        let model = TeamModel(league: fixture.league, teamID: fixture.mine.id, session: session, live: live, leagues: leagues)
        await model.reload()
        #expect(model.rounds == rounds)
        #expect(model.problem == nil)
        #expect(server.received.contains { $0.url?.path() == "/leagues/\(fixture.league.id)/teams/\(fixture.mine.id)/rounds" })
    }

    @Test("Only the owner of an active league moves players; a move saves right away")
    func teamEditing() async throws {
        let fixture = Fixture()
        let server = StubServer()
        let (session, live, leagues) = try await environment(fixture, server)
        let team = fixture.team()
        server.reply { request in teamOrRounds(request, team) }

        let mine = TeamModel(league: fixture.league, teamID: fixture.mine.id, session: session, live: live, leagues: leagues)
        let theirs = TeamModel(league: fixture.league, teamID: fixture.other.id, session: session, live: live, leagues: leagues)
        #expect(mine.canEdit && !theirs.canEdit)
        let drafting = TeamModel(league: Fixture(status: .drafting).league, teamID: fixture.mine.id, session: session, live: live, leagues: leagues)
        #expect(!drafting.canEdit)

        await mine.reload()
        await theirs.reload()
        let starter = try #require(team.players.first { $0.starterIndex == 4 })
        #expect(theirs.moves(for: starter.player.id).isEmpty)
        let move = try #require(mine.moves(for: starter.player.id).first)
        await mine.apply(move)
        let sent = server.received.last
        #expect(sent?.httpMethod == "PUT")
        #expect(sent?.url?.path() == "/leagues/\(fixture.league.id)/teams/\(fixture.mine.id)/lineup")
        let request = try body(LineupRequest.self, of: sent)
        #expect(request.entries.first { $0.playerID == starter.player.id }?.starterIndex == nil)
        #expect(mine.problem == nil)
    }

    @Test("A refused move puts the lineup back and shows why")
    func teamRefused() async throws {
        let fixture = Fixture()
        let server = StubServer()
        let (session, live, leagues) = try await environment(fixture, server)
        let team = fixture.team()
        server.reply { request in
            request.httpMethod == "PUT" ? .json(409, ServerJSON.error("Some players are locked.", code: APIErrorCode.rosterRejected))
                : teamOrRounds(request, team)
        }
        let model = TeamModel(league: fixture.league, teamID: fixture.mine.id, session: session, live: live, leagues: leagues)
        await model.reload()
        let starter = try #require(team.players.first { $0.starterIndex == 4 })
        await model.apply(try #require(model.moves(for: starter.player.id).first))
        #expect(model.team == team)
        #expect(model.problem == "Some players are locked.")
    }

    @Test("The team reloads for its own rosterChanged, not other teams'")
    func teamLive() async throws {
        let fixture = Fixture()
        let server = StubServer()
        let fake = FakeLiveServer()
        let (session, live, leagues) = try await environment(fixture, server, fake)
        let team = fixture.team()
        server.reply { request in teamOrRounds(request, team) }
        let model = TeamModel(league: fixture.league, teamID: fixture.mine.id, session: session, live: live, leagues: leagues)
        let run = Task { await model.run() }
        defer { run.cancel() }

        let channel = LiveChannel.league(fixture.league.id)
        #expect(await eventually { fake.latest != nil && model.team != nil })
        let socket = try #require(fake.latest)
        socket.confirmSubscribe(channel, at: 0)
        let loads = { server.received.count { $0.url?.path().hasSuffix("/teams/\(fixture.mine.id)") == true } }
        #expect(await eventually { loads() == 2 })  // the first load, then the resync

        socket.push(.rosterChanged(teamID: fixture.other.id), on: channel, sequence: 1)
        socket.push(.rosterChanged(teamID: fixture.mine.id), on: channel, sequence: 2)
        #expect(await eventually { loads() == 3 })
        try await Task.sleep(for: .milliseconds(100))
        #expect(loads() == 3)
    }

    @Test("Dropping sends the player")
    func drop() async throws {
        let fixture = Fixture()
        let server = StubServer()
        let (session, live, leagues) = try await environment(fixture, server)
        let team = fixture.team()
        server.reply { request in teamOrRounds(request, team) }
        let model = TeamModel(league: fixture.league, teamID: fixture.mine.id, session: session, live: live, leagues: leagues)
        let player = team.players[0].player
        await model.drop(player)
        #expect(server.received.last?.url?.path().hasSuffix("/drop") == true)
        #expect(try body(DropPlayerRequest.self, of: server.received.last).playerID == player.id)
    }

    // MARK: Players

    @Test("Each player gets the right pickup: add, add with a drop, claim, or nothing")
    func pickups() async throws {
        let fixture = Fixture()
        let server = StubServer()
        let (session, live, leagues) = try await environment(fixture, server)
        let full = fixture.team()
        let model = PlayersModel(league: fixture.league, session: session, live: live, leagues: leagues)
        server.reply { request in
            request.url?.path().hasSuffix("/players") == true ? .json(200, ServerJSON.encode(PlayerListResponse(total: 0, players: [])))
                : .json(200, ServerJSON.encode(full))
        }
        await model.reload()

        var free = SampleData.players[0]
        #expect(model.pickup(for: free) == .addWithDrop)
        free.isClaimOnly = true
        #expect(model.pickup(for: free) == .claim)
        var owned = SampleData.players[1]
        owned.fantasyTeamID = fixture.other.id
        #expect(model.pickup(for: owned) == .unavailable)
        var out = SampleData.players[2]
        out.school.isEliminated = true
        #expect(model.pickup(for: out) == .unavailable)

        let open = fixture.team(openSpots: 1)
        server.reply { request in
            request.url?.path().hasSuffix("/players") == true ? .json(200, ServerJSON.encode(PlayerListResponse(total: 0, players: [])))
                : .json(200, ServerJSON.encode(open))
        }
        await model.reload()
        #expect(model.pickup(for: SampleData.players[0]) == .add)
        #expect(model.droppable.allSatisfy { !$0.isLocked })
        // Bench first, then the lowest projected.
        let order = model.droppable.map { ($0.starterIndex == nil, $0.player.projectedTournamentPoints) }
        #expect(order.first?.0 == true && order.last?.0 == false)
        #expect(zip(order, order.dropFirst()).allSatisfy { $0.0 != $1.0 || $0.1 <= $1.1 })
    }

    @Test("Adding with a drop and claiming send the right requests")
    func addAndClaim() async throws {
        let fixture = Fixture()
        let server = StubServer()
        let (session, live, leagues) = try await environment(fixture, server)
        let team = fixture.team()
        let target = SampleData.players[0]
        let claim = WaiverClaimResponse(id: UUID(), teamID: fixture.mine.id, addPlayer: PlayerReference(id: target.id, name: target.name),
                                        dropPlayer: nil, rank: 1, submittedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                        status: .pending, failureReason: nil, processedAt: nil)
        server.reply { request in
            let path = request.url?.path() ?? ""
            if path.hasSuffix("/players") { return .json(200, ServerJSON.encode(PlayerListResponse(total: 0, players: []))) }
            if path.hasSuffix("/waiver-claims") { return .json(201, ServerJSON.encode(claim)) }
            return .json(200, ServerJSON.encode(team))
        }
        let model = PlayersModel(league: fixture.league, session: session, live: live, leagues: leagues)
        let drop = team.players[4].player

        await model.add(target, dropping: drop)
        let added = try #require(server.received.last { $0.url?.path().hasSuffix("/add") == true })
        #expect(added.url?.path() == "/leagues/\(fixture.league.id)/teams/\(fixture.mine.id)/add")
        #expect(try body(AddPlayerRequest.self, of: added) == AddPlayerRequest(playerID: target.id, dropPlayerID: drop.id))
        #expect(model.notice?.contains("dropped \(drop.name)") == true)

        await model.claim(target)
        let claimed = try #require(server.received.last { $0.url?.path().hasSuffix("/waiver-claims") == true })
        #expect(try body(AddPlayerRequest.self, of: claimed) == AddPlayerRequest(playerID: target.id))
        #expect(model.problem == nil)
    }

    @Test("Ownership filters and paging ask the server for the right page")
    func paging() async throws {
        let fixture = Fixture()
        let server = StubServer()
        let (session, live, leagues) = try await environment(fixture, server)
        let first = (0..<50).map { SampleData.player("P\($0)", .center, school: "State", seed: 2, points: 1, projected: 1) }
        let second = (0..<10).map { SampleData.player("Q\($0)", .center, school: "State", seed: 2, points: 1, projected: 1) }
        server.reply { request in
            let offset = request.url?.query()?.contains("offset=50") == true
            return .json(200, ServerJSON.encode(PlayerListResponse(total: 60, players: offset ? second : first)))
        }
        let model = PlayersModel(league: fixture.league, session: session, live: live, leagues: leagues)
        await model.loadPlayers()
        #expect(model.players.count == 50 && model.hasMore)
        #expect(server.received.last?.url?.query()?.contains("available=true") == true)
        #expect(server.received.last?.url?.query()?.contains("eliminated=false") == true)

        await model.loadMore()
        #expect(model.players.count == 60 && !model.hasMore)

        model.ownership = .owned
        await model.loadPlayers()
        #expect(server.received.last?.url?.query()?.contains("available=false") == true)
        model.ownership = .all
        await model.loadPlayers()
        #expect(server.received.last?.url?.query()?.contains("available") == false)
    }

    // MARK: Waivers

    @Test("Reordering sends every claim in the new order; cancelling deletes one")
    func waivers() async throws {
        let fixture = Fixture()
        let server = StubServer()
        let (session, live, _) = try await environment(fixture, server)
        let claims = (0..<3).map { index in
            WaiverClaimResponse(id: UUID(), teamID: fixture.mine.id, addPlayer: PlayerReference(id: UUID(), name: "Add \(index)"),
                                dropPlayer: nil, rank: index + 1, submittedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                status: .pending, failureReason: nil, processedAt: nil)
        }
        let response = WaiversResponse(order: fixture.league.teams, lastRunAt: nil, myClaims: claims, lastResults: [])
        let reordered = [claims[2], claims[0], claims[1]]
        server.reply { request in
            switch request.httpMethod {
            case "PUT": .json(200, ServerJSON.encode(reordered))
            case "DELETE": StubServer.Reply(status: 204, body: Data())
            default: .json(200, ServerJSON.encode(response))
            }
        }
        let model = WaiversModel(league: fixture.league, session: session, live: live)
        await model.reload()
        await model.move(from: IndexSet(integer: 2), to: 0)
        #expect(try body(ClaimOrderRequest.self, of: server.received.last).claimIDs == reordered.map(\.id))
        #expect(model.waivers?.myClaims.map(\.id) == reordered.map(\.id))

        await model.cancel(reordered[0])
        #expect(server.received.last?.httpMethod == "DELETE")
        #expect(server.received.last?.url?.path() == "/leagues/\(fixture.league.id)/waiver-claims/\(reordered[0].id)")
        #expect(model.waivers?.myClaims.count == 2)
    }
}
