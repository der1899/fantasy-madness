import FantasyCore
import Foundation
import Synchronization
import Testing
@testable import FantasyMadness

@MainActor
@Suite("Standings, bracket, and simulation controls")
struct TournamentModelTests {
    let league = LeagueResponse(
        id: UUID(), name: "Test", status: .active, commissionerUserID: ServerJSON.userID, settings: .defaults(teamCount: 2),
        teams: [TeamResponse(id: UUID(), name: "Mine", ownerUserID: ServerJSON.userID, draftPosition: 1),
                TeamResponse(id: UUID(), name: "CPU 1", ownerUserID: nil, draftPosition: 2)],
        inviteCode: nil
    )

    func environment(_ server: StubServer, _ fake: FakeLiveServer = FakeLiveServer()) async throws -> (Session, LiveConnection, LeagueStore) {
        let session = try await signedInSession(server)
        let live = LiveConnection(session: session, transport: fake, retryDelays: [.milliseconds(20)])
        let leagues = LeagueStore(session: session, defaults: UserDefaults(suiteName: "tournament-\(UUID().uuidString)") ?? .standard)
        return (session, live, leagues)
    }

    func standings(status: LeagueStatus, champions: [UUID] = []) -> StandingsResponse {
        StandingsResponse(status: status, rows: league.teams.enumerated().map { index, team in
            StandingRow(rank: index + 1, team: team, starterPoints: Decimal(100 - index), benchPoints: 0,
                        pointsByRound: [], playersAlive: 5, projectedPointsRemaining: 50)
        }, champions: champions)
    }

    func game(_ round: TournamentRound, _ status: GameStatus) -> BracketGame {
        let a = SchoolResponse(id: UUID(), name: "A", seed: 1, region: "East", isEliminated: false)
        let b = SchoolResponse(id: UUID(), name: "B", seed: 16, region: "East", isEliminated: false)
        return BracketGame(id: UUID(), round: round, tipOff: Date(timeIntervalSince1970: 1_800_000_000), status: status,
                           teams: [BracketTeam(school: a, score: nil), BracketTeam(school: b, score: nil)],
                           winnerID: status == .final ? a.id : nil)
    }

    // MARK: Standings

    @Test("Standings reload on standingsChanged; champions come from the response")
    func standingsLive() async throws {
        let server = StubServer()
        let fake = FakeLiveServer()
        let (session, live, leagues) = try await environment(server, fake)
        let response = standings(status: .active)
        server.reply { _ in .json(200, ServerJSON.encode(response)) }
        let model = StandingsModel(league: league, session: session, live: live, leagues: leagues)
        let run = Task { await model.run() }
        defer { run.cancel() }

        #expect(await eventually { fake.latest != nil && model.standings != nil })
        #expect(model.myTeamID == league.teams[0].id)
        #expect(model.champions.isEmpty)
        let socket = try #require(fake.latest)
        let channel = LiveChannel.league(league.id)
        socket.confirmSubscribe(channel, at: 0)
        let loads = { server.received.count { $0.url?.path().hasSuffix("/standings") == true } }
        #expect(await eventually { loads() == 2 })
        socket.push(.standingsChanged, on: channel, sequence: 1)
        #expect(await eventually { loads() == 3 })
    }

    @Test("When the league completes, standings show the champion and reload the league")
    func standingsComplete() async throws {
        let server = StubServer()
        let (session, live, leagues) = try await environment(server)
        var completed = league
        completed.status = .complete
        let finished = completed
        let response = standings(status: .complete, champions: [league.teams[1].id])
        server.reply { request in
            request.url?.path() == "/leagues/\(finished.id)" ? .json(200, ServerJSON.encode(finished)) : .json(200, ServerJSON.encode(response))
        }
        let model = StandingsModel(league: league, session: session, live: live, leagues: leagues)
        await model.reload()
        #expect(model.champions.map(\.team.name) == ["CPU 1"])
        #expect(server.received.last?.url?.path() == "/leagues/\(league.id)")
    }

    // MARK: Bracket

    @Test("The bracket opens on the current round and follows it, unless the user picked another")
    func bracketRounds() async throws {
        let server = StubServer()
        let (session, live, _) = try await environment(server)
        let firstFourDone = BracketResponse(rounds: [
            .init(round: .firstFour, games: [game(.firstFour, .final)]),
            .init(round: .roundOf64, games: [game(.roundOf64, .scheduled)]),
        ])
        let allDone = BracketResponse(rounds: [
            .init(round: .firstFour, games: [game(.firstFour, .final)]),
            .init(round: .roundOf64, games: [game(.roundOf64, .final)]),
            .init(round: .roundOf32, games: [game(.roundOf32, .inProgress)]),
        ])
        let next = Mutex(false)
        server.reply { _ in .json(200, ServerJSON.encode(next.withLock { $0 } ? allDone : firstFourDone)) }
        let model = BracketModel(session: session, live: live)

        await model.reload()
        #expect(model.round == .roundOf64)
        #expect(model.rounds == [.firstFour, .roundOf64])

        next.withLock { $0 = true }
        await model.reload()
        #expect(model.round == .roundOf32)

        model.round = .firstFour
        await model.reload()
        #expect(model.round == .firstFour)
        #expect(model.games.first?.status == .final)
    }

    @Test("Stepping moves one round at a time and stops at the ends")
    func bracketStep() async throws {
        let server = StubServer()
        let (session, live, _) = try await environment(server)
        let response = BracketResponse(rounds: [
            .init(round: .firstFour, games: [game(.firstFour, .final)]),
            .init(round: .roundOf64, games: [game(.roundOf64, .scheduled)]),
        ])
        server.reply { _ in .json(200, ServerJSON.encode(response)) }
        let model = BracketModel(session: session, live: live)
        await model.reload()
        #expect(model.round == .roundOf64)
        model.step(1)
        #expect(model.round == .roundOf64)
        model.step(-1)
        #expect(model.round == .firstFour)
        #expect(model.games(in: .firstFour).first?.status == .final)
        model.step(-1)
        #expect(model.round == .firstFour)
    }

    @Test("A game loads under the league's scoring and knows the user's team")
    func gameDetail() async throws {
        let server = StubServer()
        let (session, live, leagues) = try await environment(server)
        let bracketGame = game(.roundOf64, .final)
        let mine = try #require(league.teams.first)
        let line = GamePlayerLine(player: PlayerReference(id: UUID(), name: "Jalen Carter"), position: .pointGuard,
                                  stats: StatLine(points: 20), fantasyPoints: 20, fantasyTeamID: mine.id, isStarter: true)
        let detail = GameDetailResponse(game: bracketGame, teams: bracketGame.teams.map { GameBoxScoreTeam(school: $0.school, players: [line]) })
        server.reply { _ in .json(200, ServerJSON.encode(detail)) }
        let model = GameDetailModel(league: league, gameID: bracketGame.id, session: session, live: live, leagues: leagues)
        await model.reload()
        #expect(model.detail == detail)
        #expect(model.myTeamID == mine.id)
        #expect(model.teamName(mine.id) == "Mine")
        #expect(server.received.last?.url?.path() == "/leagues/\(league.id)/games/\(bracketGame.id)")
    }

    @Test("Box score lines leave out zero stats")
    func boxScoreSummary() {
        #expect(StatLine(points: 18, rebounds: 7, assists: 0, steals: 0, blocks: 1, turnovers: 2).boxScoreSummary == "18 PTS · 7 REB · 1 BLK · 2 TO")
        #expect(StatLine(points: 0, rebounds: 3, assists: 0, steals: 0, blocks: 0, turnovers: 0).boxScoreSummary == "3 REB")
        #expect(StatLine(points: 0, rebounds: 0, assists: 0, steals: 0, blocks: 0, turnovers: 0).boxScoreSummary == "0 PTS")
    }

    @Test("The bracket reloads on tournament updates")
    func bracketLive() async throws {
        let server = StubServer()
        let fake = FakeLiveServer()
        let (session, live, _) = try await environment(server, fake)
        let response = BracketResponse(rounds: [.init(round: .roundOf64, games: [game(.roundOf64, .scheduled)])])
        server.reply { _ in .json(200, ServerJSON.encode(response)) }
        let model = BracketModel(session: session, live: live)
        let run = Task { await model.run() }
        defer { run.cancel() }

        #expect(await eventually { fake.latest?.requests == [LiveRequest(action: .subscribe, channel: .tournament)] })
        let socket = try #require(fake.latest)
        socket.confirmSubscribe(.tournament, at: 4)
        let loads = { server.received.count { $0.url?.path() == "/tournament/bracket" } }
        #expect(await eventually { loads() == 2 })
        socket.push(.gameFinal(game(.roundOf64, .final)), on: .tournament, sequence: 5)
        #expect(await eventually { loads() == 3 })
    }

    @Test("No tournament yet points to the Simulation screen")
    func bracketEmpty() async throws {
        let server = StubServer()
        let (session, live, _) = try await environment(server)
        server.reply { _ in .json(404, ServerJSON.error("No tournament has been loaded yet.", code: APIErrorCode.noTournament)) }
        let model = BracketModel(session: session, live: live)
        await model.reload()
        #expect(model.problem?.contains("More › Simulation") == true)
    }

    // MARK: Simulation controls

    @Test("Advancing and setting the speed send the right requests and show the new status")
    func simulationControls() async throws {
        let server = StubServer()
        let (session, _, leagues) = try await environment(server)
        let status = SimulationStatusResponse(seed: 7, simulatedTime: Date(timeIntervalSince1970: 1_805_000_000), speed: 60,
                                              eventsPlayed: 12, currentRound: .roundOf64, nextEventAt: nil, isComplete: false)
        let tournament = TournamentResponse(seed: 7, currentRound: .roundOf64, isComplete: false, firstTipOff: nil, teamCount: 68, playerCount: 884)
        server.reply { request in
            switch request.url?.path() {
            case "/tournament": .json(200, ServerJSON.encode(tournament))
            case "/leagues": .json(200, ServerJSON.encode([LeagueResponse]()))
            default: .json(200, ServerJSON.encode(status))
            }
        }
        let model = SimulationModel(session: session, leagues: leagues)

        await model.advance(.hours, hours: 6)
        let advance = try #require(server.received.first { $0.url?.path() == "/admin/sim/advance" })
        #expect(try JSONCoding.decoder.decode(AdvanceSimulationRequest.self, from: try #require(advance.httpBody))
                == AdvanceSimulationRequest(mode: .hours, hours: 6))
        #expect(model.status?.eventsPlayed == 12)
        #expect(model.tournament?.currentRound == .roundOf64)
        #expect(server.received.last?.url?.path() == "/leagues")  // leagues reload after time moves

        await model.setSpeed(60)
        let speed = try #require(server.received.first { $0.url?.path() == "/admin/sim/speed" })
        #expect(try JSONCoding.decoder.decode(SetSimulationSpeedRequest.self, from: try #require(speed.httpBody)).speed == 60)
    }

    @Test("A restart with leagues in progress asks to force; a server without simulation mode says so")
    func simulationErrors() async throws {
        let server = StubServer()
        let (session, _, leagues) = try await environment(server)
        server.reply { request in
            request.url?.path() == "/leagues" ? .json(200, "[]")
                : .json(409, ServerJSON.error("1 league(s) have already started drafting.", code: APIErrorCode.leaguesInProgress))
        }
        let model = SimulationModel(session: session, leagues: leagues)
        await model.start(seed: 7, force: false)
        #expect(model.needsForceConfirmation)
        model.cancelForce()
        #expect(!model.needsForceConfirmation && model.problem == nil)

        server.reply { request in
            request.url?.path() == "/leagues" ? .json(200, "[]") : .json(404, ServerJSON.error("Not Found"))
        }
        await model.advance(.nextEvent)
        #expect(model.problem?.contains("SIMULATION_MODE=true") == true)
    }
}
