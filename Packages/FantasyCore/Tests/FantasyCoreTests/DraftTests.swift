import Foundation
import Testing
@testable import FantasyCore

@Suite("Draft (RULES.md §4)")
struct DraftTests {
    let leagueID = UUID()
    let topSeed = NCAATeam(name: "Top", seed: 1, region: "East")
    let lowSeed = NCAATeam(name: "Low", seed: 16, region: "East")
    let outSeed = NCAATeam(name: "Out", seed: 8, region: "West", isEliminated: true)
    /// Before any games: every team's next round is the Round of 64.
    let noGames = TournamentSchedule(games: [])

    func makeTeams(_ count: Int) -> [FantasyTeam] {
        (1...count).map { FantasyTeam(leagueID: leagueID, name: "Team \($0)", ownerUserID: nil, draftPosition: $0) }
    }

    func player(_ name: String, _ position: Position, school: NCAATeam, points: Decimal) -> Player {
        Player(name: name, ncaaTeamID: school.id, position: position, seasonAverages: SeasonAverages(points: points))
    }

    // MARK: Order

    @Test("Snake order reverses every other round")
    func snakeOrder() {
        let teams = makeTeams(3)
        let order = Draft.snakeOrder(teams: teams, rounds: 3)
        let ids = teams.map(\.id)
        #expect(order.map(\.teamID) == [ids[0], ids[1], ids[2], ids[2], ids[1], ids[0], ids[0], ids[1], ids[2]])
        #expect(order.map(\.overall) == Array(1...9))
        #expect(order[4].round == 2)
        #expect(order[4].pickInRound == 2)
    }

    @Test("Each team drafts a full roster")
    func draftLength() {
        let settings = LeagueSettings.defaults(teamCount: 4)
        let draft = Draft(teams: makeTeams(4), settings: settings)
        #expect(draft.order.count == 40)
    }

    @Test("Random draft positions are 1...n and repeatable with the same seed")
    func randomPositions() {
        let teams = makeTeams(8)
        var first = SeededGenerator(seed: 42)
        var second = SeededGenerator(seed: 42)
        let a = Draft.randomDraftPositions(for: teams, using: &first)
        let b = Draft.randomDraftPositions(for: teams, using: &second)

        #expect(a.map(\.draftPosition) == Array(1...8))
        #expect(Set(a.map(\.id)) == Set(teams.map(\.id)))
        #expect(a.map(\.id) == b.map(\.id))
    }

    // MARK: Picks

    @Test("A pick goes into the first empty starter slot the player can fill")
    func pickPlacement() throws {
        let teams = makeTeams(2)
        let guardPlayer = player("Guard", .guard, school: topSeed, points: 10)
        let pool = PlayerPool(players: [guardPlayer], ncaaTeams: [topSeed])
        var draft = Draft(teams: teams, settings: .defaults(teamCount: 2))

        try draft.pick(guardPlayer.id, by: teams[0].id, in: pool)
        #expect(draft.rosters[teams[0].id]?.entries == [RosterEntry(playerID: guardPlayer.id, slot: .starter(0))])
        #expect(draft.currentSlot?.teamID == teams[1].id)
    }

    @Test("Invalid picks are rejected")
    func invalidPicks() throws {
        let teams = makeTeams(2)
        let good = player("Good", .center, school: topSeed, points: 10)
        let eliminated = player("Gone", .center, school: outSeed, points: 10)
        let pool = PlayerPool(players: [good, eliminated], ncaaTeams: [topSeed, outSeed])
        var draft = Draft(teams: teams, settings: .defaults(teamCount: 2))

        #expect(throws: DraftError.notOnTheClock(teams[1].id)) {
            try draft.pick(good.id, by: teams[1].id, in: pool)
        }
        let unknownID = UUID()
        #expect(throws: DraftError.unknownPlayer(unknownID)) {
            try draft.pick(unknownID, by: teams[0].id, in: pool)
        }
        #expect(throws: DraftError.playerEliminated(eliminated.id)) {
            try draft.pick(eliminated.id, by: teams[0].id, in: pool)
        }

        try draft.pick(good.id, by: teams[0].id, in: pool)
        #expect(throws: DraftError.playerAlreadyDrafted(good.id)) {
            try draft.pick(good.id, by: teams[1].id, in: pool)
        }
    }

    @Test("A pick with no roster spot is rejected")
    func noRosterSpot() throws {
        // 5 starters, no bench.
        let settings = LeagueSettings(teamCount: 20, rosterSize: 5)
        let team = makeTeams(1)[0]
        let first = player("C1", .center, school: topSeed, points: 10)
        let second = player("C2", .center, school: topSeed, points: 10)
        let pool = PlayerPool(players: [first, second], ncaaTeams: [topSeed])
        var draft = Draft(teams: [team], settings: settings)

        try draft.pick(first.id, by: team.id, in: pool)
        #expect(throws: DraftError.noRosterSpot(second.id)) {
            try draft.pick(second.id, by: team.id, in: pool)
        }
    }

    @Test("Picking after the draft is over is rejected")
    func draftComplete() throws {
        let settings = LeagueSettings(teamCount: 20, rosterSize: 5)
        let team = makeTeams(1)[0]
        let players = LineupMode.strict.starterPositions.map { player($0.rawValue, $0, school: topSeed, points: 1) }
        let extra = player("Extra", .center, school: topSeed, points: 1)
        let pool = PlayerPool(players: players + [extra], ncaaTeams: [topSeed])
        var draft = Draft(teams: [team], settings: settings)

        for p in players { try draft.pick(p.id, by: team.id, in: pool) }
        #expect(draft.isComplete)
        #expect(throws: DraftError.draftComplete) {
            try draft.pick(extra.id, by: team.id, in: pool)
        }
    }

    // MARK: Auto-pick

    @Test("Auto-pick uses projected points for the rest of the tournament, not per game")
    func autoPickUsesSurvival() throws {
        let team = makeTeams(1)[0]
        // Per game: star 20 × 1 = 20; underdog 5 × 4.75 = 23.75 (default 0.25).
        // For the tournament: star ≈ 20 × 3.99 games ≈ 80; underdog ≈ 23.75 × 1.03 ≈ 24.
        let star = player("Star", .center, school: topSeed, points: 20)
        let underdog = player("Underdog", .center, school: lowSeed, points: 5)
        let pool = PlayerPool(players: [star, underdog], ncaaTeams: [topSeed, lowSeed])
        let settings = LeagueSettings.defaults(teamCount: 2)
        var draft = Draft(teams: [team], settings: settings)

        #expect(settings.projectedPoints(for: underdog.seasonAverages, seed: 16)
            > settings.projectedPoints(for: star.seasonAverages, seed: 1))
        let pick = try draft.autoPick(in: pool, schedule: noGames)
        #expect(pick.playerID == star.id)
        #expect(pick.isAutoPick)
    }

    @Test("Auto-pick prefers filling an empty starter slot over a better bench player")
    func autoPickNeededPosition() throws {
        let team = makeTeams(1)[0]
        let firstCenter = player("C1", .center, school: topSeed, points: 50)
        let secondCenter = player("C2", .center, school: topSeed, points: 40)
        let pointGuard = player("PG", .pointGuard, school: topSeed, points: 5)
        let pool = PlayerPool(players: [firstCenter, secondCenter, pointGuard], ncaaTeams: [topSeed])
        var draft = Draft(teams: [team], settings: .defaults(teamCount: 2))

        try draft.pick(firstCenter.id, by: team.id, in: pool)
        #expect(try draft.autoPick(in: pool, schedule: noGames).playerID == pointGuard.id)
    }

    @Test("Auto-pick skips eliminated players")
    func autoPickSkipsEliminated() throws {
        let team = makeTeams(1)[0]
        let eliminated = player("Gone", .center, school: outSeed, points: 99)
        let alive = player("Alive", .center, school: topSeed, points: 1)
        let pool = PlayerPool(players: [eliminated, alive], ncaaTeams: [topSeed, outSeed])
        var draft = Draft(teams: [team], settings: .defaults(teamCount: 2))

        #expect(try draft.autoPick(in: pool, schedule: noGames).playerID == alive.id)
    }

    @Test("Auto-pick fails when no player fits")
    func autoPickNoPlayers() {
        let team = makeTeams(1)[0]
        var draft = Draft(teams: [team], settings: .defaults(teamCount: 2))
        #expect(throws: DraftError.noEligiblePlayer) {
            try draft.autoPick(in: PlayerPool(players: [], ncaaTeams: []), schedule: noGames)
        }
    }

    @Test("Replaying saved events rebuilds the same draft")
    func replay() throws {
        let teams = makeTeams(3)
        let settings = LeagueSettings.defaults(teamCount: 3)
        let schools = [topSeed, lowSeed]
        let players = (0..<40).map { player("P\($0)", Position.allCases[$0 % 5], school: schools[$0 % 2], points: Decimal($0)) }
        let pool = PlayerPool(players: players, ncaaTeams: schools)

        var draft = Draft(teams: teams, settings: settings)
        var events: [Draft.Event] = []
        try draft.pick(players[0].id, by: teams[0].id, in: pool)
        events.append(.pick(playerID: players[0].id, isAutoPick: false))
        draft.skipCurrentPick()
        events.append(.skip)
        for _ in 0..<5 {
            let pick = try draft.autoPick(in: pool, schedule: noGames)
            events.append(.pick(playerID: pick.playerID, isAutoPick: true))
        }

        let rebuilt = Draft(teams: teams, settings: settings, replaying: events, pool: pool)
        #expect(rebuilt.picks == draft.picks)
        #expect(rebuilt.skippedSlots == draft.skippedSlots)
        #expect(rebuilt.rosters == draft.rosters)
        #expect(rebuilt.currentSlot == draft.currentSlot)
    }

    @Test("Replaying keeps picks whose team has since been eliminated (RULES.md §4)")
    func replayAfterElimination() {
        let team = makeTeams(1)[0]
        var school = lowSeed
        let pick = player("Drafted early", .center, school: school, points: 10)
        school.isEliminated = true
        let pool = PlayerPool(players: [pick], ncaaTeams: [school])

        let rebuilt = Draft(teams: [team], settings: .defaults(teamCount: 2), replaying: [.pick(playerID: pick.id, isAutoPick: false)], pool: pool)
        #expect(rebuilt.picks.map(\.playerID) == [pick.id])
        #expect(rebuilt.rosters[team.id]?.entries == [RosterEntry(playerID: pick.id, slot: .starter(4))])
    }

    @Test("A skipped pick moves the draft to the next team")
    func skipPick() {
        let teams = makeTeams(2)
        var draft = Draft(teams: teams, settings: .defaults(teamCount: 2))
        draft.skipCurrentPick()

        #expect(draft.skippedSlots.map(\.teamID) == [teams[0].id])
        #expect(draft.currentSlot?.teamID == teams[1].id)
        #expect(draft.currentSlot?.overall == 2)
        #expect(draft.picks.isEmpty)
    }

    @Test("An all-CPU draft completes with valid rosters")
    func fullCPUDraft() throws {
        let teams = makeTeams(4)
        let settings = LeagueSettings.defaults(teamCount: 4)
        let schools = [topSeed, lowSeed]
        let players = (0..<100).map { index in
            player("P\(index)", Position.allCases[index % 5], school: schools[index % 2], points: Decimal(index % 17))
        }
        let pool = PlayerPool(players: players, ncaaTeams: schools)
        var draft = Draft(teams: teams, settings: settings)

        while !draft.isComplete { try draft.autoPick(in: pool, schedule: noGames) }

        #expect(draft.picks.count == 40)
        #expect(draft.draftedPlayerIDs.count == 40)
        for team in teams {
            let roster = try #require(draft.rosters[team.id])
            #expect(roster.entries.count == 10)
            #expect(settings.validationErrors(for: roster, players: pool.players).isEmpty)
        }
    }
}
