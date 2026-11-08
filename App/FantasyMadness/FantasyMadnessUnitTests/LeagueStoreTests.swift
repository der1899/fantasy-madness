import FantasyCore
import Foundation
import Testing
@testable import FantasyMadness

@MainActor
@Suite("League store")
struct LeagueStoreTests {
    let me = UserResponse(id: ServerJSON.userID, username: "eddie")

    func league(_ name: String, status: LeagueStatus = .setup, commissioner: UUID? = nil, teams: Int = 2) -> LeagueResponse {
        var members = [TeamResponse(id: UUID(), name: "Mine", ownerUserID: ServerJSON.userID, draftPosition: nil)]
        for number in 1..<max(teams, 1) {
            members.append(TeamResponse(id: UUID(), name: "CPU \(number)", ownerUserID: nil, draftPosition: nil))
        }
        return LeagueResponse(id: UUID(), name: name, status: status, commissionerUserID: commissioner ?? ServerJSON.userID,
                              settings: .defaults(teamCount: 4), teams: members, inviteCode: "ABCD2345")
    }

    /// A signed-in session and a league store, both talking to `server`.
    /// Pass `defaults` to share a saved selection between stores.
    func signedIn(_ server: StubServer, defaults: UserDefaults? = nil) async throws -> (Session, LeagueStore) {
        let defaults = defaults ?? UserDefaults(suiteName: "LeagueStoreTests-\(UUID().uuidString)") ?? .standard
        defaults.set(server.baseURL.absoluteString, forKey: "serverURL")
        let session = Session(tokens: InMemoryTokenStore(token: "token-123"), defaults: defaults, urlSession: StubServer.urlSession)
        server.reply { request in
            request.url?.path() == "/me" ? .json(200, ServerJSON.user()) : nil
        }
        await session.restore()
        try #require(session.user != nil)
        return (session, LeagueStore(session: session, defaults: defaults))
    }

    @Test("Loading lists leagues and selects the first")
    func load() async throws {
        let server = StubServer()
        let (_, store) = try await signedIn(server)
        let leagues = [league("Alpha"), league("Beta")]
        server.reply { _ in .json(200, ServerJSON.encode(leagues)) }

        await store.load()
        #expect(store.hasLoaded)
        #expect(store.leagues.map(\.name) == ["Alpha", "Beta"])
        #expect(store.selected?.name == "Alpha")
    }

    @Test("The selected league is remembered, and a stale one falls back to the first")
    func rememberedSelection() async throws {
        let server = StubServer()
        let defaults = UserDefaults(suiteName: "LeagueStoreTests-\(UUID().uuidString)") ?? .standard
        let (_, store) = try await signedIn(server, defaults: defaults)
        let leagues = [league("Alpha"), league("Beta")]
        server.reply { _ in .json(200, ServerJSON.encode(leagues)) }
        await store.load()
        store.selectedID = leagues[1].id

        let (_, relaunched) = try await signedIn(server, defaults: defaults)
        server.reply { _ in .json(200, ServerJSON.encode(leagues)) }
        await relaunched.load()
        #expect(relaunched.selected?.name == "Beta")

        server.reply { _ in .json(200, ServerJSON.encode([leagues[0]])) }
        await relaunched.load()
        #expect(relaunched.selected?.name == "Alpha")
    }

    @Test("A failed load says why, and leaves no leagues")
    func loadFails() async throws {
        let server = StubServer()
        let (_, store) = try await signedIn(server)
        server.reply { _ in nil }
        await store.load()
        #expect(store.hasLoaded)
        #expect(store.leagues.isEmpty)
        #expect(store.loadError?.contains("Can't reach the server") == true)
    }

    @Test("Creating sends the request, adds the league in name order, and selects it")
    func create() async throws {
        let server = StubServer()
        let (_, store) = try await signedIn(server)
        let existing = league("Zeta")
        let created = league("Alpha")
        server.reply { request in
            request.httpMethod == "POST" ? .json(201, ServerJSON.encode(created)) : .json(200, ServerJSON.encode([existing]))
        }
        await store.load()

        let request = CreateLeagueRequest(name: "Alpha", teamName: "Mine", settings: .defaults(teamCount: 4))
        try await store.create(request)
        #expect(store.leagues.map(\.name) == ["Alpha", "Zeta"])
        #expect(store.selectedID == created.id)
        let sent = try #require(server.received.last)
        #expect(sent.url?.path() == "/leagues")
        #expect(try JSONCoding.decoder.decode(CreateLeagueRequest.self, from: try #require(sent.httpBody)) == request)
    }

    @Test("Joining looks up and joins with the normalized code, then selects the league")
    func join() async throws {
        let server = StubServer()
        let (_, store) = try await signedIn(server)
        let joined = league("Friends", commissioner: UUID())
        let preview = InvitePreviewResponse(leagueID: joined.id, name: "Friends", status: .setup, commissionerUsername: "pal",
                                            settings: joined.settings, teamCount: 1, canJoin: true)
        server.reply { request in
            request.httpMethod == "GET" ? .json(200, ServerJSON.encode(preview)) : .json(200, ServerJSON.encode(joined))
        }

        #expect(try await store.previewInvite(code: " abcd2345 ").name == "Friends")
        try await store.join(code: "abcd2345", teamName: "Underdogs")
        #expect(server.received.map { $0.url?.path() } == ["/me", "/invites/ABCD2345", "/invites/ABCD2345/join"])
        #expect(store.selected?.name == "Friends")
        #expect(store.isCommissioner(of: joined) == false)
    }

    @Test("Commissioner actions replace the league with the server's answer")
    func commissionerActions() async throws {
        let server = StubServer()
        let (_, store) = try await signedIn(server)
        let original = league("Alpha", teams: 2)
        var filledLeague = original
        filledLeague.teams = league("Alpha", teams: 4).teams
        let filled = filledLeague
        server.reply { request in
            request.url?.path().hasSuffix("cpu-teams") == true ? .json(200, ServerJSON.encode(filled)) : .json(200, ServerJSON.encode([original]))
        }
        await store.load()
        #expect(store.isCommissioner(of: original))
        #expect(store.myTeam(in: original)?.name == "Mine")

        try await store.fillWithCPUTeams(original.id)
        #expect(store.selected?.teams.count == 4)
        #expect(store.leagues.count == 1)
    }

    @Test("Starting the draft reloads the league to show it drafting")
    func startDraft() async throws {
        let server = StubServer()
        let (_, store) = try await signedIn(server)
        let setup = league("Alpha", teams: 4)
        var draftingLeague = setup
        draftingLeague.status = .drafting
        let drafting = draftingLeague
        let draft = DraftResponse(status: .drafting, teams: drafting.teams, rounds: 10, picks: [], currentPick: nil,
                                  pickDeadline: nil, isComplete: false)
        server.reply { request in
            switch request.url?.path() {
            case "/leagues": .json(200, ServerJSON.encode([setup]))
            case "/leagues/\(setup.id)/draft/start": .json(200, ServerJSON.encode(draft))
            default: .json(200, ServerJSON.encode(drafting))
            }
        }
        await store.load()
        try await store.startDraft(setup.id)
        #expect(store.selected?.status == .drafting)
    }

    @Test("Errors come back with the server's message, and a 401 signs out")
    func errors() async throws {
        let server = StubServer()
        let (session, store) = try await signedIn(server)
        let setup = league("Alpha")
        server.reply { request in
            request.url?.path() == "/leagues" ? .json(200, ServerJSON.encode([setup]))
                : .json(404, ServerJSON.error("No tournament has been loaded yet.", code: APIErrorCode.noTournament))
        }
        await store.load()
        let error = await #expect(throws: APIClientError.self) { try await store.startDraft(setup.id) }
        #expect(error?.code == APIErrorCode.noTournament)
        #expect(session.user != nil)

        server.reply { _ in .json(401, ServerJSON.error("Unauthorized")) }
        await #expect(throws: APIClientError.self) { try await store.refresh(setup.id) }
        #expect(session.state == .signedOut)
    }
}
