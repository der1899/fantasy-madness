import FantasyCore
import Fluent
import Testing
import VaporTesting
@testable import App

@Suite("Draft routes (RULES.md §4)")
struct DraftRouteTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// A loaded tournament and a league of `teamCount` with the commissioner,
    /// any `others`, and CPU teams filling the rest. Pick timers use a paused
    /// clock the test moves by hand.
    func setUp(
        _ app: Application,
        teamCount: Int = 4,
        others: [String] = [],
        configure: (inout LeagueSettings) -> Void = { _ in }
    ) async throws -> (commish: AuthResponse, others: [AuthResponse], league: LeagueResponse, clock: SimulatedClock) {
        let clock = SimulatedClock(start: start, speed: 0)
        app.draftClock = clock
        let commish = try await app.signup("commish")
        var settings = LeagueSettings.defaults(teamCount: teamCount)
        configure(&settings)
        let league = try await app.createLeague(as: commish, settings: settings)
        var users: [AuthResponse] = []
        for name in others {
            let user = try await app.signup(name)
            try await app.join(league, as: user)
            users.append(user)
        }
        try await app.testing().test(.POST, "leagues/\(league.id)/cpu-teams", beforeRequest: { $0.authorize(commish) })
        try await app.startSimulation(as: commish)
        return (commish, users, league, clock)
    }

    @discardableResult
    func send(
        _ app: Application, _ method: HTTPMethod, _ path: String, as auth: AuthResponse,
        body: (any Content)? = nil, expect status: HTTPStatus = .ok
    ) async throws -> DraftResponse? {
        var result: DraftResponse?
        try await app.testing().test(method, path, beforeRequest: { req in
            req.authorize(auth)
            if let body { try req.content.encode(body) }
        }) { res in
            #expect(res.status == status, "\(method) \(path): \(res.body.string)")
            if res.status == .ok { result = try res.content.decode(DraftResponse.self) }
        }
        return result
    }

    func startDraft(_ app: Application, _ league: LeagueResponse, as auth: AuthResponse) async throws -> DraftResponse {
        try #require(try await send(app, .POST, "leagues/\(league.id)/draft/start", as: auth))
    }

    /// The team the user owns in the draft.
    func teamID(of user: AuthResponse, in draft: DraftResponse) throws -> UUID {
        try #require(draft.teams.first { $0.ownerUserID == user.user.id }?.id)
    }

    // MARK: Starting

    @Test("Starting randomizes draft order, locks setup, and CPU teams pick until a person is up")
    func startDraft() async throws {
        try await withTestApp { app in
            let (commish, _, league, _) = try await setUp(app)
            let draft = try await startDraft(app, league, as: commish)

            #expect(draft.status == .drafting)
            #expect(draft.teams.compactMap(\.draftPosition) == [1, 2, 3, 4])
            #expect(draft.rounds == 10)
            let current = try #require(draft.currentPick)
            #expect(current.teamID == (try teamID(of: commish, in: draft)))
            // Every pick before the commissioner's turn was a CPU auto-pick.
            #expect(draft.picks.count == current.overall - 1)
            #expect(draft.picks.allSatisfy { $0.isAutoPick })
            #expect(draft.pickDeadline == start.addingTimeInterval(60))

            // Settings are locked once the draft starts.
            try await app.testing().test(.PATCH, "leagues/\(league.id)/settings", beforeRequest: { req in
                req.authorize(commish)
                try req.content.encode(UpdateSettingsRequest(settings: .defaults(teamCount: 4)))
            }) { res in
                #expect(res.status == .conflict)
            }
        }
    }

    @Test("Starting needs the commissioner, a full league, and a loaded tournament")
    func startRequirements() async throws {
        try await withTestApp { app in
            let commish = try await app.signup("commish")
            let member = try await app.signup("member")
            let league = try await app.createLeague(as: commish, settings: .defaults(teamCount: 4))
            try await app.join(league, as: member)

            // Not full.
            try await send(app, .POST, "leagues/\(league.id)/draft/start", as: commish, expect: .conflict)
            try await app.testing().test(.POST, "leagues/\(league.id)/cpu-teams", beforeRequest: { $0.authorize(commish) })
            // No tournament yet.
            try await send(app, .POST, "leagues/\(league.id)/draft/start", as: commish, expect: .notFound)
            try await app.startSimulation(as: commish)
            // Not the commissioner.
            try await send(app, .POST, "leagues/\(league.id)/draft/start", as: member, expect: .forbidden)
            // Works now; starting again doesn't.
            try await send(app, .POST, "leagues/\(league.id)/draft/start", as: commish)
            try await send(app, .POST, "leagues/\(league.id)/draft/start", as: commish, expect: .conflict)
        }
    }

    @Test("A draft can't start once a scoring game has tipped off; non-scoring First Four games don't count")
    func startBlockedAfterTipOff() async throws {
        try await withTestApp { app in
            let (commish, _, league, _) = try await setUp(app)
            let firstFour = try #require(try await GameRecord.query(on: app.db).filter(\.$round == .firstFour).first())
            firstFour.status = .inProgress
            try await firstFour.save(on: app.db)

            // First Four scoring is off by default, so this doesn't block.
            try await send(app, .POST, "leagues/\(league.id)/draft/start", as: commish)
        }
        try await withTestApp { app in
            let (commish, _, league, _) = try await setUp(app) { $0.countsFirstFour = true }
            let firstFour = try #require(try await GameRecord.query(on: app.db).filter(\.$round == .firstFour).first())
            firstFour.status = .inProgress
            try await firstFour.save(on: app.db)

            try await app.testing().test(.POST, "leagues/\(league.id)/draft/start", beforeRequest: { $0.authorize(commish) }) { res in
                #expect(res.status == .conflict)
                let error = try res.content.decode(APIErrorResponse.self)
                #expect(error.code == APIErrorCode.tournamentStarted)
            }
        }
    }

    // MARK: Picking

    @Test("The owner on the clock can pick; the pick lands on their roster")
    func pick() async throws {
        try await withTestApp { app in
            let (commish, _, league, _) = try await setUp(app)
            let draft = try await startDraft(app, league, as: commish)
            let myTeam = try teamID(of: commish, in: draft)

            var choice: PlayerSummary?
            try await app.testing().test(.GET, "leagues/\(league.id)/players?available=true&limit=1", beforeRequest: { $0.authorize(commish) }) { res in
                choice = try res.content.decode(PlayerListResponse.self).players.first
            }
            let player = try #require(choice)

            let after = try #require(try await send(app, .POST, "leagues/\(league.id)/draft/picks", as: commish, body: MakePickRequest(playerID: player.id)))
            let mine = try #require(after.picks.first { $0.playerID == player.id })
            #expect(mine.slot.teamID == myTeam)
            #expect(!mine.isAutoPick)
            #expect(mine.playerName == player.name)
            #expect(mine.pickedAt != nil)

            let entry = try #require(try await RosterEntryRecord.query(on: app.db).filter(\.$playerID == player.id).first())
            #expect(entry.$team.id == myTeam)

            // The player is no longer available.
            try await app.testing().test(.GET, "leagues/\(league.id)/players?available=true&limit=200", beforeRequest: { $0.authorize(commish) }) { res in
                let list = try res.content.decode(PlayerListResponse.self)
                #expect(!list.players.contains { $0.id == player.id })
                #expect(list.total == 884 - after.picks.count)
            }
        }
    }

    @Test("Picks are refused off the clock, for drafted or eliminated players, and for non-members")
    func pickRejected() async throws {
        try await withTestApp { app in
            let (commish, others, league, _) = try await setUp(app, others: ["second"])
            var draft = try await startDraft(app, league, as: commish)
            let humans = [commish, others[0]]
            func onClock(_ draft: DraftResponse) throws -> (up: AuthResponse, waiting: AuthResponse) {
                let teamID = try #require(draft.currentPick?.teamID)
                let up = try #require(humans.first { draft.teams.first(where: { $0.id == teamID })?.ownerUserID == $0.user.id })
                return (up, humans.first { $0.user.id != up.user.id } ?? up)
            }
            let players = try await PlayerRecord.query(on: app.db).all()
            func undrafted(_ draft: DraftResponse) throws -> PlayerRecord {
                try #require(players.first { record in !draft.picks.contains { $0.playerID == record.id } })
            }

            // Make sure at least one player has been drafted.
            if draft.picks.isEmpty {
                let (up, _) = try onClock(draft)
                draft = try #require(try await send(app, .POST, "leagues/\(league.id)/draft/picks", as: up, body: MakePickRequest(playerID: undrafted(draft).requireID())))
            }
            let taken = try #require(draft.picks.compactMap(\.playerID).first)
            let (up, waiting) = try onClock(draft)

            // Off the clock, already drafted, unknown.
            try await send(app, .POST, "leagues/\(league.id)/draft/picks", as: waiting, body: MakePickRequest(playerID: undrafted(draft).requireID()), expect: .conflict)
            try await send(app, .POST, "leagues/\(league.id)/draft/picks", as: up, body: MakePickRequest(playerID: taken), expect: .conflict)
            try await send(app, .POST, "leagues/\(league.id)/draft/picks", as: up, body: MakePickRequest(playerID: UUID()), expect: .notFound)

            // Eliminate a school, then try to draft one of its undrafted players.
            let gone = try undrafted(draft)
            let school = try #require(try await NCAATeamRecord.find(gone.$ncaaTeam.id, on: app.db))
            school.isEliminated = true
            try await school.save(on: app.db)
            try await send(app, .POST, "leagues/\(league.id)/draft/picks", as: up, body: MakePickRequest(playerID: gone.requireID()), expect: .conflict)

            // Non-members can't see the draft; nothing above changed whose turn it is.
            let outsider = try await app.signup("outsider")
            try await send(app, .GET, "leagues/\(league.id)/draft", as: outsider, expect: .notFound)
            let after = try #require(try await send(app, .GET, "leagues/\(league.id)/draft", as: up))
            #expect(after.currentPick == draft.currentPick)
        }
    }

    // MARK: Timers and auto-picks

    @Test("When the timer runs out, the team on the clock gets an auto-pick and the next timer starts")
    func timerExpires() async throws {
        try await withTestApp { app in
            let (commish, _, league, clock) = try await setUp(app)
            let before = try await startDraft(app, league, as: commish)
            let myTeam = try teamID(of: commish, in: before)

            clock.advance(to: start.addingTimeInterval(59))
            #expect(try await app.drafts.processExpiredPicks(now: clock.now, on: app.db) == 0)

            clock.advance(to: start.addingTimeInterval(61))
            #expect(try await app.drafts.processExpiredPicks(now: clock.now, on: app.db) == 1)

            let after = try #require(try await send(app, .GET, "leagues/\(league.id)/draft", as: commish))
            let mine = try #require(after.picks.first { $0.slot.teamID == myTeam })
            #expect(mine.isAutoPick)
            if !after.isComplete, after.currentPick?.teamID == myTeam {
                #expect(after.pickDeadline == clock.now.addingTimeInterval(60))
            }
        }
    }

    @Test("Viewing the draft catches up on an expired timer")
    func viewCatchesUp() async throws {
        try await withTestApp { app in
            let (commish, _, league, clock) = try await setUp(app)
            let before = try await startDraft(app, league, as: commish)
            clock.advance(to: start.addingTimeInterval(120))

            let after = try #require(try await send(app, .GET, "leagues/\(league.id)/draft", as: commish))
            #expect(after.picks.count > before.picks.count)
        }
    }

    @Test("With no timer there's no deadline; the commissioner can force an auto-pick, others can't")
    func noTimer() async throws {
        try await withTestApp { app in
            let (commish, others, league, clock) = try await setUp(app, others: ["member"]) { $0.pickTimer = .off }
            let before = try await startDraft(app, league, as: commish)
            #expect(before.pickDeadline == nil)

            clock.advance(to: start.addingTimeInterval(3600))
            #expect(try await app.drafts.processExpiredPicks(now: clock.now, on: app.db) == 0)

            try await send(app, .POST, "leagues/\(league.id)/draft/force-autopick", as: others[0], expect: .forbidden)
            let after = try #require(try await send(app, .POST, "leagues/\(league.id)/draft/force-autopick", as: commish))
            #expect(after.picks.count > before.picks.count)
            #expect(after.picks.first { $0.slot.overall == before.currentPick?.overall }?.isAutoPick == true)
        }
    }

    // MARK: Finishing

    @Test("A full draft finishes with valid, non-overlapping rosters and an active league")
    func fullDraft() async throws {
        try await withTestApp { app in
            let (commish, _, league, _) = try await setUp(app)
            var draft = try await startDraft(app, league, as: commish)
            while !draft.isComplete {
                draft = try #require(try await send(app, .POST, "leagues/\(league.id)/draft/force-autopick", as: commish))
            }

            #expect(draft.status == .active)
            #expect(draft.currentPick == nil)
            #expect(draft.pickDeadline == nil)
            #expect(draft.picks.count == 4 * 10)

            let entries = try await RosterEntryRecord.query(on: app.db).all()
            #expect(entries.count == 40)
            #expect(Set(entries.map(\.playerID)).count == 40)
            let players = Dictionary(uniqueKeysWithValues: try await PlayerRecord.query(on: app.db).all().map { (try $0.requireID(), try $0.model()) })
            let settings = LeagueSettings.defaults(teamCount: 4)
            for (teamID, teamEntries) in Dictionary(grouping: entries, by: { $0.$team.id }) {
                let roster = Roster(teamID: teamID, entries: teamEntries.map(\.entry))
                #expect(settings.validationErrors(for: roster, players: players).isEmpty)
            }

            // Picking after the draft is over is refused.
            try await send(app, .POST, "leagues/\(league.id)/draft/force-autopick", as: commish, expect: .conflict)
        }
    }

    @Test("A draft that's already started keeps going after games tip off (RULES.md §4)")
    func continuesAfterTipOff() async throws {
        try await withTestApp { app in
            let (commish, _, league, _) = try await setUp(app)
            let before = try await startDraft(app, league, as: commish)
            for game in try await GameRecord.query(on: app.db).all() {
                game.status = .inProgress
                try await game.save(on: app.db)
            }
            let after = try #require(try await send(app, .POST, "leagues/\(league.id)/draft/force-autopick", as: commish))
            #expect(after.picks.count > before.picks.count)
        }
    }

    @Test("A forced simulation restart clears the draft and rosters")
    func forcedRestartClearsDraft() async throws {
        try await withTestApp { app in
            let (commish, _, league, _) = try await setUp(app)
            _ = try await startDraft(app, league, as: commish)
            // The commissioner may pick first, so make one pick to be sure a
            // roster exists before the restart.
            try await send(app, .POST, "leagues/\(league.id)/draft/force-autopick", as: commish)
            #expect(try await RosterEntryRecord.query(on: app.db).count() > 0)

            try await app.startSimulation(as: commish, seed: 12, force: true)
            #expect(try await DraftPickRecord.query(on: app.db).count() == 0)
            #expect(try await RosterEntryRecord.query(on: app.db).count() == 0)
            let draft = try #require(try await send(app, .GET, "leagues/\(league.id)/draft", as: commish))
            #expect(draft.status == .setup)
            #expect(draft.teams.allSatisfy { $0.draftPosition == nil })
        }
    }
}
