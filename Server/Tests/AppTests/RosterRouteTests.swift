import FantasyCore
import Fluent
import Testing
import VaporTesting
@testable import App

@Suite("Rosters and waivers (RULES.md §2, §6, §7)")
struct RosterRouteTests {
    /// March 1, 2027: after the draft, before any game.
    let beforeTournament = Date(timeIntervalSince1970: 1_803_945_600)

    struct League {
        var commish: AuthResponse
        var second: AuthResponse
        var league: LeagueResponse
        var clock: SimulatedClock
        var commishTeam: UUID
        var secondTeam: UUID
    }

    /// Two people and two CPU teams, drafted, with tournament time paused
    /// before the first game.
    func setUp(_ app: Application, configure: (inout LeagueSettings) -> Void = { _ in }) async throws -> League {
        app.draftClock = SimulatedClock(start: beforeTournament, speed: 0)
        let clock = SimulatedClock(start: beforeTournament, speed: 0)
        app.tournamentClock = clock

        let commish = try await app.signup("commish")
        let second = try await app.signup("second")
        var settings = LeagueSettings.defaults(teamCount: 4)
        configure(&settings)
        let league = try await app.createLeague(as: commish, settings: settings)
        try await app.join(league, as: second)
        try await app.testing().test(.POST, "leagues/\(league.id)/cpu-teams", beforeRequest: { $0.authorize(commish) })
        try await app.startSimulation(as: commish)

        var draft: DraftResponse?
        try await app.testing().test(.POST, "leagues/\(league.id)/draft/start", beforeRequest: { $0.authorize(commish) }) { res in
            draft = try res.content.decode(DraftResponse.self)
        }
        while draft?.isComplete == false {
            try await app.testing().test(.POST, "leagues/\(league.id)/draft/force-autopick", beforeRequest: { $0.authorize(commish) }) { res in
                draft = try res.content.decode(DraftResponse.self)
            }
        }
        let teams = try #require(draft?.teams)
        return League(
            commish: commish, second: second, league: league, clock: clock,
            commishTeam: try #require(teams.first { $0.ownerUserID == commish.user.id }?.id),
            secondTeam: try #require(teams.first { $0.ownerUserID == second.user.id }?.id)
        )
    }

    func team(_ app: Application, _ l: League, _ teamID: UUID, as auth: AuthResponse) async throws -> TeamDetailResponse {
        var result: TeamDetailResponse?
        try await app.testing().test(.GET, "leagues/\(l.league.id)/teams/\(teamID)", beforeRequest: { $0.authorize(auth) }) { res in
            #expect(res.status == .ok)
            result = try res.content.decode(TeamDetailResponse.self)
        }
        return try #require(result)
    }

    /// Sends a request and returns the status, plus the error body if it failed.
    @discardableResult
    func send(_ app: Application, _ method: HTTPMethod, _ path: String, as auth: AuthResponse, body: (any Content)? = nil) async throws -> (HTTPStatus, APIErrorResponse?) {
        var status = HTTPStatus.ok
        var error: APIErrorResponse?
        try await app.testing().test(method, path, beforeRequest: { req in
            req.authorize(auth)
            if let body { try req.content.encode(body) }
        }) { res in
            status = res.status
            if res.status.code >= 400 { error = try? res.content.decode(APIErrorResponse.self) }
        }
        return (status, error)
    }

    func players(_ app: Application, _ l: League, query: String) async throws -> PlayerListResponse {
        var result: PlayerListResponse?
        try await app.testing().test(.GET, "leagues/\(l.league.id)/players\(query)", beforeRequest: { $0.authorize(l.commish) }) { res in
            result = try res.content.decode(PlayerListResponse.self)
        }
        return try #require(result)
    }

    /// The best unowned player who can be added instantly (not in a drop wait).
    func freeAgent(_ app: Application, _ l: League) async throws -> PlayerSummary {
        try #require(try await players(app, l, query: "?available=true&limit=50").players.first { !$0.isClaimOnly })
    }

    func lineup(_ detail: TeamDetailResponse) -> LineupRequest {
        LineupRequest(entries: detail.players.map { .init(playerID: $0.player.id, starterIndex: $0.starterIndex) })
    }

    // MARK: Viewing

    @Test("Any member can view any team; outsiders can't")
    func viewTeams() async throws {
        try await withTestApp { app in
            let l = try await setUp(app)
            let mine = try await team(app, l, l.commishTeam, as: l.commish)
            #expect(mine.players.count == 10)
            #expect(mine.openSpots == 0)
            #expect(mine.starterPositions == LineupMode.strict.starterPositions)
            #expect(mine.players.allSatisfy { !$0.isLocked && $0.player.fantasyTeamID == l.commishTeam })

            _ = try await team(app, l, l.commishTeam, as: l.second)
            let outsider = try await app.signup("outsider")
            let (status, _) = try await send(app, .GET, "leagues/\(l.league.id)/teams/\(l.commishTeam)", as: outsider)
            #expect(status == .notFound)
        }
    }

    // MARK: Lineups

    @Test("The owner can swap a bench player into a starting spot he can play")
    func swapLineup() async throws {
        try await withTestApp { app in
            let l = try await setUp(app)
            let detail = try await team(app, l, l.commishTeam, as: l.commish)
            let slots = detail.starterPositions
            let (benchPlayer, starter) = try #require(detail.players.lazy.compactMap { bench -> (RosterPlayer, RosterPlayer)? in
                guard bench.starterIndex == nil else { return nil }
                guard let starter = detail.players.first(where: { s in
                    s.starterIndex.map { bench.player.position.canFill(slots[$0]) } ?? false
                }) else { return nil }
                return (bench, starter)
            }.first)

            var request = lineup(detail)
            request.entries = request.entries.map { entry in
                if entry.playerID == benchPlayer.player.id { return .init(playerID: entry.playerID, starterIndex: starter.starterIndex) }
                if entry.playerID == starter.player.id { return .init(playerID: entry.playerID, starterIndex: nil) }
                return entry
            }
            let (status, _) = try await send(app, .PUT, "leagues/\(l.league.id)/teams/\(l.commishTeam)/lineup", as: l.commish, body: request)
            #expect(status == .ok)

            let after = try await team(app, l, l.commishTeam, as: l.commish)
            #expect(after.players.first { $0.player.id == benchPlayer.player.id }?.starterIndex == starter.starterIndex)
            #expect(after.players.first { $0.player.id == starter.player.id }?.starterIndex == nil)
        }
    }

    @Test("Bad lineups get friendly reasons: wrong players, ineligible spots, and someone else's team")
    func badLineups() async throws {
        try await withTestApp { app in
            let l = try await setUp(app)
            let detail = try await team(app, l, l.commishTeam, as: l.commish)
            let path = "leagues/\(l.league.id)/teams/\(l.commishTeam)/lineup"

            var missing = lineup(detail)
            missing.entries.removeLast()
            #expect(try await send(app, .PUT, path, as: l.commish, body: missing).0 == .badRequest)

            // Put a center in the point guard spot.
            let slots = detail.starterPositions
            let pgIndex = try #require(slots.firstIndex(of: .pointGuard))
            let center = try #require(detail.players.first { !$0.player.position.canFill(.pointGuard) })
            var ineligible = lineup(detail)
            ineligible.entries = ineligible.entries.map { entry in
                if entry.playerID == center.player.id { return .init(playerID: entry.playerID, starterIndex: pgIndex) }
                if entry.starterIndex == pgIndex { return .init(playerID: entry.playerID, starterIndex: center.starterIndex) }
                return entry
            }
            let (status, error) = try await send(app, .PUT, path, as: l.commish, body: ineligible)
            #expect(status == .badRequest)
            #expect(error?.code == APIErrorCode.rosterRejected)
            #expect(error?.details.contains { $0.contains("can't play PG") } == true)

            #expect(try await send(app, .PUT, path, as: l.second, body: lineup(detail)).0 == .forbidden)
        }
    }

    // MARK: Locks

    @Test("Players whose game has started can't be moved or dropped, and locked free agents can't be added")
    func locks() async throws {
        try await withTestApp { app in
            let l = try await setUp(app)
            let detail = try await team(app, l, l.commishTeam, as: l.commish)
            let games = try await GameRecord.query(on: app.db).filter(\.$round == .roundOf64).all()
            // The rostered player whose game tips off first, so the rest of the
            // roster is still unlocked at that moment.
            let (rostered, game) = try #require(detail.players.compactMap { p -> (RosterPlayer, GameRecord)? in
                games.first { $0.firstTeamID == p.player.school.id || $0.secondTeamID == p.player.school.id }.map { (p, $0) }
            }.min { $0.1.tipOff < $1.1.tipOff })
            l.clock.advance(to: game.tipOff.addingTimeInterval(60))

            let locked = try await team(app, l, l.commishTeam, as: l.commish)
            #expect(locked.players.first { $0.player.id == rostered.player.id }?.isLocked == true)

            let (dropStatus, dropError) = try await send(app, .POST, "leagues/\(l.league.id)/teams/\(l.commishTeam)/drop", as: l.commish, body: DropPlayerRequest(playerID: rostered.player.id))
            #expect(dropStatus == .conflict)
            #expect(dropError?.details == ["\(rostered.player.name) is locked."])

            // A free agent from the same game can't be picked up either.
            let schools = [game.firstTeamID, game.secondTeamID]
            let lockedFreeAgent = try #require(try await players(app, l, query: "?available=true&limit=200").players.first { schools.contains($0.school.id) })
            let unlockedDrop = try #require(locked.players.first { !$0.isLocked })
            let (addStatus, addError) = try await send(app, .POST, "leagues/\(l.league.id)/teams/\(l.commishTeam)/add", as: l.commish,
                                                       body: AddPlayerRequest(playerID: lockedFreeAgent.id, dropPlayerID: unlockedDrop.player.id))
            #expect(addStatus == .conflict)
            #expect(addError?.details == ["\(lockedFreeAgent.name) is locked."])
        }
    }

    // MARK: Adds and drops

    @Test("Dropping opens a spot; a free agent can then be added instantly into it")
    func dropThenAdd() async throws {
        try await withTestApp { app in
            let l = try await setUp(app)
            let detail = try await team(app, l, l.commishTeam, as: l.commish)
            let dropped = try #require(detail.players.last)
            let base = "leagues/\(l.league.id)/teams/\(l.commishTeam)"

            let fa = try await freeAgent(app, l)
            #expect(try await send(app, .POST, "\(base)/add", as: l.commish, body: AddPlayerRequest(playerID: fa.id)).1?.reason
                == WaiverFailure.noRosterSpot.message)

            #expect(try await send(app, .POST, "\(base)/drop", as: l.commish, body: DropPlayerRequest(playerID: dropped.player.id)).0 == .ok)
            #expect(try await team(app, l, l.commishTeam, as: l.commish).openSpots == 1)

            #expect(try await send(app, .POST, "\(base)/add", as: l.commish, body: AddPlayerRequest(playerID: fa.id)).0 == .ok)
            let after = try await team(app, l, l.commishTeam, as: l.commish)
            #expect(after.players.contains { $0.player.id == fa.id })
            #expect(after.openSpots == 0)

            let kinds = try await TransactionRecord.query(on: app.db).all().map(\.kind)
            #expect(kinds == [.drop, .add])
        }
    }

    @Test("Add with a drop swaps in one step; owned and eliminated players can't be added")
    func addWithDrop() async throws {
        try await withTestApp { app in
            let l = try await setUp(app)
            let mine = try await team(app, l, l.commishTeam, as: l.commish)
            let theirs = try await team(app, l, l.secondTeam, as: l.second)
            let base = "leagues/\(l.league.id)/teams/\(l.commishTeam)"
            let drop = try #require(mine.players.first).player.id

            let owned = try #require(theirs.players.first).player.id
            #expect(try await send(app, .POST, "\(base)/add", as: l.commish, body: AddPlayerRequest(playerID: owned, dropPlayerID: drop)).1?.reason
                == WaiverFailure.playerAlreadyOwned.message)

            // A free agent who can play the dropped starter's spot, so a legal
            // lineup always exists whatever the random draft produced.
            let dropped = try #require(mine.players.first)
            let spot = try #require(dropped.starterIndex.map { mine.starterPositions[$0] })
            let fa = try #require(try await players(app, l, query: "?available=true&position=\(spot.rawValue)&limit=1").players.first)
            #expect(try await send(app, .POST, "\(base)/add", as: l.commish, body: AddPlayerRequest(playerID: fa.id, dropPlayerID: drop)).0 == .ok)
            let after = try await team(app, l, l.commishTeam, as: l.commish)
            #expect(after.players.contains { $0.player.id == fa.id })
            #expect(!after.players.contains { $0.player.id == drop })

            let another = try await freeAgent(app, l)
            let anotherSchool = try #require(try await NCAATeamRecord.find(another.school.id, on: app.db))
            anotherSchool.isEliminated = true
            try await anotherSchool.save(on: app.db)
            #expect(try await send(app, .POST, "\(base)/add", as: l.commish, body: AddPlayerRequest(playerID: another.id, dropPlayerID: fa.id)).1?.reason
                == WaiverFailure.playerEliminated.message)
        }
    }

    // MARK: Drop wait

    @Test("By default, a dropped player is claim-only until the next batch")
    func dropWaitUntilBatch() async throws {
        try await withTestApp { app in
            let l = try await setUp(app)
            let detail = try await team(app, l, l.commishTeam, as: l.commish)
            let dropped = try #require(detail.players.last).player
            try await send(app, .POST, "leagues/\(l.league.id)/teams/\(l.commishTeam)/drop", as: l.commish, body: DropPlayerRequest(playerID: dropped.id))

            let listed = try await players(app, l, query: "?search=\(dropped.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")
            #expect(listed.players.first { $0.id == dropped.id }?.isClaimOnly == true)

            // Drop a bench player (listed last) so a legal lineup always exists.
            let other = try #require(try await team(app, l, l.secondTeam, as: l.second).players.last).player.id
            let addPath = "leagues/\(l.league.id)/teams/\(l.secondTeam)/add"
            let (status, error) = try await send(app, .POST, addPath, as: l.second, body: AddPlayerRequest(playerID: dropped.id, dropPlayerID: other))
            #expect(status == .conflict)
            #expect(error?.code == APIErrorCode.claimOnly)

            l.clock.advance(to: beforeTournament.addingTimeInterval(7 * 86_400))
            #expect(try await send(app, .POST, addPath, as: l.second, body: AddPlayerRequest(playerID: dropped.id, dropPlayerID: other)).0 == .conflict)

            try await app.rosters.runBatch(leagueID: l.league.id, now: l.clock.now, on: app.db)
            #expect(try await send(app, .POST, addPath, as: l.second, body: AddPlayerRequest(playerID: dropped.id, dropPlayerID: other)).0 == .ok)
        }
    }

    @Test("A timed drop wait ends after its period")
    func dropWaitTimed() async throws {
        try await withTestApp { app in
            let l = try await setUp(app) { $0.dropWaitPeriod = .hours1 }
            let dropped = try #require(try await team(app, l, l.commishTeam, as: l.commish).players.last).player
            try await send(app, .POST, "leagues/\(l.league.id)/teams/\(l.commishTeam)/drop", as: l.commish, body: DropPlayerRequest(playerID: dropped.id))
            // Drop a bench player (listed last) so a legal lineup always exists.
            let other = try #require(try await team(app, l, l.secondTeam, as: l.second).players.last).player.id
            let addPath = "leagues/\(l.league.id)/teams/\(l.secondTeam)/add"

            l.clock.advance(to: beforeTournament.addingTimeInterval(30 * 60))
            #expect(try await send(app, .POST, addPath, as: l.second, body: AddPlayerRequest(playerID: dropped.id, dropPlayerID: other)).0 == .conflict)
            l.clock.advance(to: beforeTournament.addingTimeInterval(61 * 60))
            #expect(try await send(app, .POST, addPath, as: l.second, body: AddPlayerRequest(playerID: dropped.id, dropPlayerID: other)).0 == .ok)
        }
    }

    // MARK: Claims

    @Test("Claims: submit, list, rank, cancel; pending claims are private")
    func claims() async throws {
        try await withTestApp { app in
            let l = try await setUp(app)
            let base = "leagues/\(l.league.id)/waiver-claims"
            let free = try await players(app, l, query: "?available=true&limit=3").players

            var ids: [UUID] = []
            for player in free {
                try await app.testing().test(.POST, base, beforeRequest: { req in
                    req.authorize(l.commish)
                    try req.content.encode(AddPlayerRequest(playerID: player.id))
                }) { res in
                    #expect(res.status == .created)
                    ids.append(try res.content.decode(WaiverClaimResponse.self).id)
                }
            }

            var reordered: [WaiverClaimResponse] = []
            try await app.testing().test(.PUT, "\(base)/order", beforeRequest: { req in
                req.authorize(l.commish)
                try req.content.encode(ClaimOrderRequest(claimIDs: ids.reversed()))
            }) { res in
                #expect(res.status == .ok)
                reordered = try res.content.decode([WaiverClaimResponse].self)
            }
            #expect(reordered.map(\.id) == ids.reversed())
            #expect(reordered.map(\.rank) == [1, 2, 3])
            #expect(try await send(app, .PUT, "\(base)/order", as: l.commish, body: ClaimOrderRequest(claimIDs: [ids[0]])).0 == .badRequest)

            #expect(try await send(app, .DELETE, "\(base)/\(ids[0])", as: l.commish).0 == .noContent)
            #expect(try await send(app, .DELETE, "\(base)/\(ids[1])", as: l.second).0 == .notFound)

            try await app.testing().test(.GET, "leagues/\(l.league.id)/waivers", beforeRequest: { $0.authorize(l.second) }) { res in
                let waivers = try res.content.decode(WaiversResponse.self)
                #expect(waivers.myClaims.isEmpty)
                #expect(waivers.lastRunAt == nil)
                #expect(waivers.order.count == 4)
            }
            try await app.testing().test(.GET, base, beforeRequest: { $0.authorize(l.commish) }) { res in
                let mine = try res.content.decode([WaiverClaimResponse].self)
                #expect(mine.map(\.id) == [ids[2], ids[1]])
            }
        }
    }

    @Test("A team can have at most 25 pending claims")
    func claimCap() async throws {
        try await withTestApp { app in
            let l = try await setUp(app)
            let free = try await players(app, l, query: "?available=true&limit=26").players
            for player in free.prefix(25) {
                #expect(try await send(app, .POST, "leagues/\(l.league.id)/waiver-claims", as: l.commish, body: AddPlayerRequest(playerID: player.id)).0 == .created)
            }
            let (status, error) = try await send(app, .POST, "leagues/\(l.league.id)/waiver-claims", as: l.commish, body: AddPlayerRequest(playerID: free[25].id))
            #expect(status == .conflict)
            #expect(error?.reason.contains("25") == true)
        }
    }

    // MARK: The batch

    @Test("The batch gives a contested player to the team first in waiver order and records why the other claim failed")
    func batch() async throws {
        try await withTestApp { app in
            let l = try await setUp(app)
            let target = try await freeAgent(app, l)
            for (user, teamID) in [(l.commish, l.commishTeam), (l.second, l.secondTeam)] {
                let drop = try #require(try await team(app, l, teamID, as: user).players.last).player.id
                #expect(try await send(app, .POST, "leagues/\(l.league.id)/waiver-claims", as: user,
                                       body: AddPlayerRequest(playerID: target.id, dropPlayerID: drop)).0 == .created)
            }

            var order: [UUID] = []
            try await app.testing().test(.GET, "leagues/\(l.league.id)/waivers", beforeRequest: { $0.authorize(l.commish) }) { res in
                order = try res.content.decode(WaiversResponse.self).order.map(\.id)
            }
            let humans = order.filter { $0 == l.commishTeam || $0 == l.secondTeam }
            let winner = try #require(humans.first)

            let results = try await app.rosters.runBatch(leagueID: l.league.id, now: l.clock.now, on: app.db)
            #expect(results.count == 2)
            #expect(results.first { $0.teamID == winner }?.status == .awarded)
            let loser = try #require(results.first { $0.teamID != winner })
            #expect(loser.status == .failed)
            #expect(loser.failureReason == WaiverFailure.playerAlreadyOwned.message)

            let winnerRoster = try await team(app, l, winner, as: l.commish)
            #expect(winnerRoster.players.contains { $0.player.id == target.id })

            // Results are visible to everyone.
            try await app.testing().test(.GET, "leagues/\(l.league.id)/waivers", beforeRequest: { $0.authorize(l.second) }) { res in
                let waivers = try res.content.decode(WaiversResponse.self)
                #expect(waivers.lastRunAt != nil)
                #expect(Set(waivers.lastResults.map(\.id)) == Set(results.map(\.id)))
                #expect(waivers.myClaims.isEmpty)
            }
        }
    }

    // MARK: Status and resets

    @Test("Rosters can't change before the draft is finished")
    func beforeDraftDone() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let league = try await app.createLeague(as: commish)
            let teamID = try #require(league.teams.first?.id)
            try await app.startSimulation(as: commish)
            let fa = try #require(try await PlayerRecord.query(on: app.db).first()?.requireID())
            let (status, _) = try await send(app, .POST, "leagues/\(league.id)/teams/\(teamID)/add", as: commish, body: AddPlayerRequest(playerID: fa))
            #expect(status == .conflict)
        }
    }

    @Test("A forced simulation restart clears claims and transactions")
    func restartClears() async throws {
        try await withTestApp { app in
            let l = try await setUp(app)
            let fa = try await freeAgent(app, l)
            try await send(app, .POST, "leagues/\(l.league.id)/waiver-claims", as: l.commish, body: AddPlayerRequest(playerID: fa.id))
            let drop = try #require(try await team(app, l, l.commishTeam, as: l.commish).players.last).player.id
            try await send(app, .POST, "leagues/\(l.league.id)/teams/\(l.commishTeam)/drop", as: l.commish, body: DropPlayerRequest(playerID: drop))

            try await app.startSimulation(as: l.commish, seed: 21, force: true)
            #expect(try await WaiverClaimRecord.query(on: app.db).count() == 0)
            #expect(try await TransactionRecord.query(on: app.db).count() == 0)
        }
    }
}
