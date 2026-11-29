import FantasyCore
import Fluent
import Foundation
import Testing
import VaporTesting
@testable import App

/// Writes real response bodies to `Web/contract-fixtures/` so the web client's
/// Zod schemas are checked against what the server actually sends
/// (docs/Web_Client_Plan.md §4).
///
/// The files are committed. Volatile values (IDs, tokens, dates, invite codes)
/// are replaced with stable placeholders and keys are sorted, so a fixture only
/// changes when a response's shape changes. Then `git diff` shows the change
/// and the web tests fail until the schemas match.
@Suite("Contract fixtures")
struct ContractFixtureTests {
    @Test("Auth, league, invite, and error responses")
    func authLeaguesAndErrors() async throws {
        try await withTestApp { app in
            var fixtures = FixtureWriter()

            // Auth
            let signupBody = try await app.body(.POST, "auth/signup", expecting: .created) { req in
                try req.content.encode(SignupRequest(username: "commish", password: "password123"))
            }
            let commish = try JSONDecoder.api.decode(AuthResponse.self, from: signupBody)
            fixtures.replace(commish.token, with: "fixture-token")
            try fixtures.write("auth-signup", signupBody)

            let loginBody = try await app.body(.POST, "auth/login", expecting: .ok) { req in
                try req.content.encode(LoginRequest(username: "commish", password: "password123"))
            }
            // Login issues a new token, so it needs its own placeholder.
            fixtures.replace(try JSONDecoder.api.decode(AuthResponse.self, from: loginBody).token, with: "fixture-token")
            try fixtures.write("auth-login", loginBody)
            try fixtures.write("me", try await app.body(.GET, "me", expecting: .ok) { $0.authorize(commish) })

            // Leagues and invites
            let createBody = try await app.body(.POST, "leagues", expecting: .created) { req in
                req.authorize(commish)
                try req.content.encode(CreateLeagueRequest(
                    name: "Office Pool",
                    teamName: "Commish Crew",
                    settings: .defaults(teamCount: 4)
                ))
            }
            let league = try JSONDecoder.api.decode(LeagueResponse.self, from: createBody)
            let code = try #require(league.inviteCode)
            fixtures.replace(code, with: "ABCD2345")
            try fixtures.write("league-create", createBody)

            // Non-default settings, including fractional stat values and a
            // disabled seed multiplier.
            var settings = LeagueSettings.defaults(teamCount: 4)
            settings.lineupMode = .simple
            settings.statValues = StatValues(point: 1, rebound: 1.5, assist: 1.5, steal: 2, block: 2, turnover: -0.5)
            settings.seedMultiplier = SeedMultiplier(isEnabled: false, value: 0.5)
            settings.countsFirstFour = true
            settings.pickTimer = .off
            settings.unlockDelayMinutes = 30
            settings.dropWaitPeriod = .hours6
            try fixtures.write("league-update-settings", try await app.body(
                .PATCH, "leagues/\(league.id)/settings", expecting: .ok
            ) { req in
                req.authorize(commish)
                try req.content.encode(UpdateSettingsRequest(settings: settings))
            })

            let friend = try await app.signup("friend")
            try fixtures.write("invite-preview", try await app.body(.GET, "invites/\(code)", expecting: .ok) {
                $0.authorize(friend)
            })
            // A member who isn't the commissioner: no invite code.
            try fixtures.write("invite-join", try await app.body(.POST, "invites/\(code)/join", expecting: .ok) { req in
                req.authorize(friend)
                try req.content.encode(JoinLeagueRequest(teamName: "Friend's Five"))
            })

            try fixtures.write("league-cpu-teams", try await app.body(
                .POST, "leagues/\(league.id)/cpu-teams", expecting: .ok
            ) { $0.authorize(commish) })
            try fixtures.write("league-show", try await app.body(.GET, "leagues/\(league.id)", expecting: .ok) {
                $0.authorize(friend)
            })
            try fixtures.write("leagues-list", try await app.body(.GET, "leagues", expecting: .ok) {
                $0.authorize(commish)
            })

            let replacedBody = try await app.body(.POST, "leagues/\(league.id)/invite-code", expecting: .ok) {
                $0.authorize(commish)
            }
            let replaced = try JSONDecoder.api.decode(LeagueResponse.self, from: replacedBody)
            fixtures.replace(try #require(replaced.inviteCode), with: "WXYZ6789")
            try fixtures.write("league-replace-invite-code", replacedBody)

            // Errors
            try fixtures.write("error-unauthorized", try await app.body(.GET, "me", expecting: .unauthorized))
            try fixtures.write("error-invalid-settings", try await app.body(.POST, "leagues", expecting: .badRequest) { req in
                req.authorize(commish)
                try req.content.encode(CreateLeagueRequest(
                    name: "Too Small",
                    teamName: "Solo",
                    settings: LeagueSettings(teamCount: 1, rosterSize: 2)
                ))
            })
            try fixtures.write("error-invalid-invite", try await app.body(.GET, "invites/NOPE2345", expecting: .notFound) {
                $0.authorize(friend)
            })
        }
    }

    @Test("Draft and player responses")
    func draftAndPlayers() async throws {
        try await withTestApp { app in
            var fixtures = FixtureWriter()
            let commish = try await app.signup("commish")
            let friend = try await app.signup("friend")
            fixtures.replace(commish.token, with: "fixture-token")
            let league = try await app.createLeague(as: commish, name: "Draft League", settings: .defaults(teamCount: 2))
            fixtures.replace(try #require(league.inviteCode), with: "ABCD2345")
            try await app.join(league, as: friend, teamName: "Friend's Five")
            try await app.startSimulation(as: commish, seed: 7)
            app.draftClock = SimulatedClock(start: Date(timeIntervalSince1970: 1_800_000_000), speed: 0)

            // Two people and no CPU teams, so nothing is picked at random.
            _ = try await app.body(.POST, "leagues/\(league.id)/draft/start", expecting: .ok) { $0.authorize(commish) }
            // The server orders teams at random; fix the order so the files
            // are the same every run: the commissioner picks first.
            for team in try await LeagueTeam.query(on: app.db).filter(\.$league.$id == league.id).all() {
                team.draftPosition = team.$owner.id == commish.user.id ? 1 : 2
                try await team.save(on: app.db)
            }
            try fixtures.write("draft-show", try await app.body(.GET, "leagues/\(league.id)/draft", expecting: .ok) {
                $0.authorize(friend)
            })

            let available = try await app.body(.GET, "leagues/\(league.id)/players?available=true&limit=3", expecting: .ok) {
                $0.authorize(commish)
            }
            try fixtures.write("players-available", available)
            let best = try #require(try JSONDecoder.api.decode(PlayerListResponse.self, from: available).players.first)
            try fixtures.write("draft-pick", try await app.body(.POST, "leagues/\(league.id)/draft/picks", expecting: .ok) { req in
                req.authorize(commish)
                try req.content.encode(MakePickRequest(playerID: best.id))
            })

            let commishTeam = try #require(league.teams.first { $0.ownerUserID == commish.user.id })
            try fixtures.write("players-fits-team", try await app.body(
                .GET, "leagues/\(league.id)/players?available=true&fitsTeam=\(commishTeam.id)&limit=2", expecting: .ok
            ) { $0.authorize(commish) })
            try fixtures.write("error-not-your-turn", try await app.body(
                .POST, "leagues/\(league.id)/draft/picks", expecting: .conflict
            ) { req in
                req.authorize(commish)
                try req.content.encode(MakePickRequest(playerID: best.id))
            })
        }
    }

    @Test("Simulation controls")
    func simulation() async throws {
        try await withTestApp { app in
            var fixtures = FixtureWriter()
            let commish = try await app.signup("commish")
            fixtures.replace(commish.token, with: "fixture-token")

            try fixtures.write("error-no-tournament", try await app.body(.GET, "admin/sim", expecting: .notFound) {
                $0.authorize(commish)
            })
            try fixtures.write("sim-start", try await app.body(.POST, "admin/sim/start", expecting: .created) { req in
                req.authorize(commish)
                try req.content.encode(StartSimulationRequest(seed: 7))
            })
            try fixtures.write("sim-status", try await app.body(.GET, "admin/sim", expecting: .ok) { $0.authorize(commish) })
            try fixtures.write("sim-speed", try await app.body(.POST, "admin/sim/speed", expecting: .ok) { req in
                req.authorize(commish)
                try req.content.encode(SetSimulationSpeedRequest(speed: 0))
            })
            try fixtures.write("sim-advance", try await app.body(.POST, "admin/sim/advance", expecting: .ok) { req in
                req.authorize(commish)
                try req.content.encode(AdvanceSimulationRequest(mode: .nextEvent))
            })

            // A league that's drafting blocks a restart unless it's forced.
            let league = try await app.createLeague(as: commish, settings: .defaults(teamCount: 2))
            fixtures.replace(try #require(league.inviteCode), with: "ABCD2345")
            _ = try await app.body(.POST, "leagues/\(league.id)/cpu-teams", expecting: .ok) { $0.authorize(commish) }
            _ = try await app.body(.POST, "leagues/\(league.id)/draft/start", expecting: .ok) { $0.authorize(commish) }
            try fixtures.write("error-leagues-in-progress", try await app.body(.POST, "admin/sim/start", expecting: .conflict) { req in
                req.authorize(commish)
                try req.content.encode(StartSimulationRequest(seed: 7))
            })
        }
    }

    @Test("Team page and round responses")
    func team() async throws {
        try await withTestApp { app in
            var fixtures = FixtureWriter()
            let commish = try await app.signup("commish")
            let friend = try await app.signup("friend")
            fixtures.replace(commish.token, with: "fixture-token")
            var settings = LeagueSettings.defaults(teamCount: 2)
            settings.rosterSize = 5
            settings.countsFirstFour = true
            let league = try await app.createLeague(as: commish, name: "Team League", settings: settings)
            fixtures.replace(try #require(league.inviteCode), with: "ABCD2345")
            let joined = try await app.join(league, as: friend, teamName: "Friend's Five")
            try await app.startSimulation(as: commish, seed: 7)
            app.draftClock = SimulatedClock(start: Date(timeIntervalSince1970: 1_800_000_000), speed: 0)

            // A fixed draft order, then best-available picks to the end, so
            // the rosters are the same every run.
            _ = try await app.body(.POST, "leagues/\(league.id)/draft/start", expecting: .ok) { $0.authorize(commish) }
            for team in try await LeagueTeam.query(on: app.db).filter(\.$league.$id == league.id).all() {
                team.draftPosition = team.$owner.id == commish.user.id ? 1 : 2
                try await team.save(on: app.db)
            }
            for _ in 0..<10 {
                _ = try await app.body(.POST, "leagues/\(league.id)/draft/force-autopick", expecting: .ok) {
                    $0.authorize(commish)
                }
            }

            // Play the First Four (it counts here), so rounds have lineups and points.
            _ = try await app.body(.POST, "admin/sim/advance", expecting: .ok) { req in
                req.authorize(commish)
                try req.content.encode(AdvanceSimulationRequest(mode: .endOfRound))
            }

            let commishTeam = try #require(league.teams.first { $0.ownerUserID == commish.user.id })
            try fixtures.write("team-show", try await app.body(.GET, "leagues/\(league.id)/teams/\(commishTeam.id)", expecting: .ok) {
                $0.authorize(friend)
            })
            let roundsBody = try await app.body(
                .GET, "leagues/\(league.id)/teams/\(commishTeam.id)/rounds", expecting: .ok
            ) { $0.authorize(commish) }
            try fixtures.write("team-rounds", roundsBody)

            // A player who played in the First Four, so his game log has a box score.
            let rounds = try JSONDecoder.api.decode(TeamRoundsResponse.self, from: roundsBody)
            let played = try #require(rounds.rounds.first?.players.first { $0.points != nil })
            try fixtures.write("player-detail", try await app.body(
                .GET, "leagues/\(league.id)/players/\(played.player.id)", expecting: .ok
            ) { $0.authorize(friend) })

            // The commissioner drops a player; he's in a drop wait, so the
            // friend claims him, dropping one of their own.
            let commishDetail = try JSONDecoder.api.decode(TeamDetailResponse.self, from: try await app.body(
                .GET, "leagues/\(league.id)/teams/\(commishTeam.id)", expecting: .ok
            ) { $0.authorize(commish) })
            let dropped = try #require(commishDetail.players.first { !$0.isLocked })
            _ = try await app.body(.POST, "leagues/\(league.id)/teams/\(commishTeam.id)/drop", expecting: .ok) { req in
                req.authorize(commish)
                try req.content.encode(DropPlayerRequest(playerID: dropped.player.id))
            }
            let friendTeam = try #require(joined.teams.first { $0.ownerUserID == friend.user.id })
            let friendDetail = try JSONDecoder.api.decode(TeamDetailResponse.self, from: try await app.body(
                .GET, "leagues/\(league.id)/teams/\(friendTeam.id)", expecting: .ok
            ) { $0.authorize(friend) })
            let friendDrop = try #require(friendDetail.players.first { !$0.isLocked })
            try fixtures.write("waiver-claim", try await app.body(.POST, "leagues/\(league.id)/waiver-claims", expecting: .created) { req in
                req.authorize(friend)
                try req.content.encode(AddPlayerRequest(playerID: dropped.player.id, dropPlayerID: friendDrop.player.id))
            })
            try fixtures.write("waivers-show", try await app.body(.GET, "leagues/\(league.id)/waivers", expecting: .ok) {
                $0.authorize(friend)
            })

            // The bracket after the First Four, a finished First Four game's
            // box scores, and the standings.
            try fixtures.write("tournament-show", try await app.body(.GET, "tournament", expecting: .ok) {
                $0.authorize(friend)
            })
            let bracketBody = try await app.body(.GET, "tournament/bracket", expecting: .ok) { $0.authorize(friend) }
            try fixtures.write("tournament-bracket", bracketBody)
            let bracket = try JSONDecoder.api.decode(BracketResponse.self, from: bracketBody)
            let firstFourGame = try #require(bracket.rounds.first?.games.first { $0.status == .final })
            try fixtures.write("game-detail", try await app.body(
                .GET, "leagues/\(league.id)/games/\(firstFourGame.id)", expecting: .ok
            ) { $0.authorize(friend) })
            try fixtures.write("standings-show", try await app.body(.GET, "leagues/\(league.id)/standings", expecting: .ok) {
                $0.authorize(friend)
            })
        }
    }
}

private extension Application {
    /// Sends a request and returns the raw response body.
    func body(
        _ method: HTTPMethod,
        _ path: String,
        expecting status: HTTPStatus,
        beforeRequest: (inout TestingHTTPRequest) async throws -> Void = { _ in }
    ) async throws -> Data {
        var body: Data?
        try await testing().test(method, path, beforeRequest: beforeRequest) { res in
            #expect(res.status == status, "\(method) \(path)")
            body = Data(res.body.string.utf8)
        }
        return try #require(body)
    }
}

private extension JSONDecoder {
    /// Matches the server's encoder (Vapor's default: ISO 8601 dates).
    static var api: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Normalizes response bodies and writes them to `Web/contract-fixtures/`.
private struct FixtureWriter {
    static let directory = URL(filePath: #filePath)
        .deletingLastPathComponent() // AppTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // Server
        .deletingLastPathComponent() // repo root
        .appending(path: "Web/contract-fixtures", directoryHint: .isDirectory)

    /// The date every ISO 8601 timestamp becomes.
    static let placeholderDate = "2026-03-17T18:00:00Z"

    /// Each distinct UUID gets the next placeholder, in the order first seen,
    /// shared across files so the same user or league keeps the same ID.
    private var ids: [String: String] = [:]
    private var exact: [String: String] = [:]

    /// Replaces an exact string value (a token or invite code) everywhere.
    mutating func replace(_ value: String, with placeholder: String) {
        exact[value] = placeholder
    }

    mutating func write(_ name: String, _ body: Data) throws {
        let json = try JSONSerialization.jsonObject(with: body, options: [.fragmentsAllowed])
        let normalized = normalize(json)
        var data = try JSONSerialization.data(
            withJSONObject: normalized,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]
        )
        data.append(contentsOf: "\n".utf8)
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try data.write(to: Self.directory.appending(path: "\(name).json"))
    }

    private mutating func normalize(_ value: Any) -> Any {
        switch value {
        case let object as [String: Any]:
            // Sorted, so placeholder IDs are numbered the same way every run.
            var result: [String: Any] = [:]
            for key in object.keys.sorted() {
                if let child = object[key] {
                    result[key] = normalize(child)
                }
            }
            return result
        case let array as [Any]:
            var result: [Any] = []
            for element in array {
                result.append(normalize(element))
            }
            return result
        case let string as String:
            return normalize(string)
        default:
            return value
        }
    }

    private mutating func normalize(_ string: String) -> String {
        if let placeholder = exact[string] {
            return placeholder
        }
        if UUID(uuidString: string) != nil {
            if let id = ids[string] {
                return id
            }
            let id = String(format: "00000000-0000-0000-0000-%012d", ids.count + 1)
            ids[string] = id
            return id
        }
        if ISO8601DateFormatter().date(from: string) != nil {
            return Self.placeholderDate
        }
        return string
    }
}
