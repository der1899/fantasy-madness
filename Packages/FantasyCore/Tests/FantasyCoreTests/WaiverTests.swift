import Foundation
import Testing
@testable import FantasyCore

@Suite("Waivers (RULES.md §7)")
struct WaiverTests {
    let leagueID = UUID()
    let school = NCAATeam(name: "Alive", seed: 4, region: "East")
    let outSchool = NCAATeam(name: "Out", seed: 5, region: "East", isEliminated: true)
    let settings = LeagueSettings.defaults(teamCount: 8)
    let start = Date(timeIntervalSince1970: 0)

    func makeTeams(_ count: Int) -> [FantasyTeam] {
        (1...count).map { FantasyTeam(leagueID: leagueID, name: "Team \($0)", ownerUserID: nil, draftPosition: $0) }
    }

    func freeAgent(_ name: String, school: NCAATeam? = nil) -> Player {
        Player(name: name, ncaaTeamID: (school ?? self.school).id, position: .center)
    }

    func claim(_ team: FantasyTeam, adds player: Player, drops: Player? = nil, minute: Int = 0, rank: Int? = nil) -> WaiverClaim {
        WaiverClaim(
            teamID: team.id, addPlayerID: player.id, dropPlayerID: drops?.id,
            submittedAt: start.addingTimeInterval(Double(minute) * 60), rank: rank
        )
    }

    func emptyRosters(_ teams: [FantasyTeam]) -> [UUID: Roster] {
        Dictionary(uniqueKeysWithValues: teams.map { ($0.id, Roster(teamID: $0.id)) })
    }

    // MARK: Drop wait period

    @Test("Players who were never dropped are never claim-only")
    func neverDropped() {
        #expect(!settings.isClaimOnly(droppedAt: nil, lastBatchAt: nil, now: start))
    }

    @Test("Until-next-batch: claim-only until a batch runs after the drop")
    func untilNextBatch() {
        var s = settings
        s.dropWaitPeriod = .untilNextBatch
        let dropped = start
        #expect(s.isClaimOnly(droppedAt: dropped, lastBatchAt: nil, now: dropped.addingTimeInterval(86_400 * 3)))
        #expect(s.isClaimOnly(droppedAt: dropped, lastBatchAt: dropped.addingTimeInterval(-60), now: dropped.addingTimeInterval(60)))
        #expect(!s.isClaimOnly(droppedAt: dropped, lastBatchAt: dropped.addingTimeInterval(60), now: dropped.addingTimeInterval(120)))
    }

    @Test("Timed waits end after the period, or earlier if a batch runs", arguments: [DropWaitPeriod.hours1, .hours2, .hours6, .hours12, .hours24])
    func timedWait(period: DropWaitPeriod) throws {
        var s = settings
        s.dropWaitPeriod = period
        let wait = try #require(period.duration)
        #expect(s.isClaimOnly(droppedAt: start, lastBatchAt: nil, now: start.addingTimeInterval(wait - 1)))
        #expect(!s.isClaimOnly(droppedAt: start, lastBatchAt: nil, now: start.addingTimeInterval(wait)))
        #expect(!s.isClaimOnly(droppedAt: start, lastBatchAt: start.addingTimeInterval(1), now: start.addingTimeInterval(2)))
    }

    @Test("Instant: dropped players can be added right away")
    func instantWait() {
        var s = settings
        s.dropWaitPeriod = .instant
        #expect(!s.isClaimOnly(droppedAt: start, lastBatchAt: nil, now: start))
    }

    // MARK: Order

    @Test("The first run uses reverse draft order")
    func firstRunOrder() {
        let teams = makeTeams(3)
        let scores = [teams[2].id: TeamScore(starterPoints: 500)]
        #expect(Waivers.order(teams: teams, scores: scores, isFirstRun: true) == [teams[2].id, teams[1].id, teams[0].id])
    }

    @Test("Later runs use reverse standings, then bench points, then reverse draft order")
    func laterRunOrder() {
        let teams = makeTeams(4)
        let scores: [UUID: TeamScore] = [
            teams[0].id: TeamScore(starterPoints: 100, benchPoints: 5),
            teams[1].id: TeamScore(starterPoints: 300),
            teams[2].id: TeamScore(starterPoints: 100, benchPoints: 5),
            teams[3].id: TeamScore(starterPoints: 100, benchPoints: 1),
        ]
        #expect(Waivers.order(teams: teams, scores: scores, isFirstRun: false)
            == [teams[3].id, teams[2].id, teams[0].id, teams[1].id])
    }

    // MARK: Processing

    @Test("The team higher in the order wins a contested player")
    func contestedClaim() {
        let teams = makeTeams(2)
        let target = freeAgent("Target")
        let pool = PlayerPool(players: [target], ncaaTeams: [school])
        let first = claim(teams[0], adds: target)
        let second = claim(teams[1], adds: target)

        let result = Waivers.process(claims: [first, second], order: [teams[1].id, teams[0].id], rosters: emptyRosters(teams), pool: pool, settings: settings)
        #expect(result.outcomes[second.id] == .awarded)
        #expect(result.outcomes[first.id] == .failed(.playerAlreadyOwned))
        #expect(result.rosters[teams[1].id]?.entries.map(\.playerID) == [target.id])
    }

    @Test("Teams take turns: one successful claim per team per turn")
    func takeTurns() {
        let teams = makeTeams(2)
        let x = freeAgent("X")
        let y = freeAgent("Y")
        let pool = PlayerPool(players: [x, y], ncaaTeams: [school])
        // Team 1 wants X then Y; team 2 wants Y. Team 2 gets Y on its first turn,
        // before team 1's second turn.
        let wantsX = claim(teams[0], adds: x, minute: 0)
        let team1WantsY = claim(teams[0], adds: y, minute: 1)
        let team2WantsY = claim(teams[1], adds: y, minute: 5)

        let result = Waivers.process(
            claims: [wantsX, team1WantsY, team2WantsY], order: [teams[0].id, teams[1].id],
            rosters: emptyRosters(teams), pool: pool, settings: settings
        )
        #expect(result.outcomes[wantsX.id] == .awarded)
        #expect(result.outcomes[team2WantsY.id] == .awarded)
        #expect(result.outcomes[team1WantsY.id] == .failed(.playerAlreadyOwned))
    }

    @Test("A team's ranked claims go first, in rank order, before unranked claims")
    func rankedClaims() {
        let team = makeTeams(1)[0]
        let players = (0..<3).map { freeAgent("P\($0)") }
        let pool = PlayerPool(players: players, ncaaTeams: [school])
        let oldestUnranked = claim(team, adds: players[0], minute: 0)
        let rankedSecond = claim(team, adds: players[1], minute: 1, rank: 2)
        let rankedFirst = claim(team, adds: players[2], minute: 2, rank: 1)

        #expect([oldestUnranked, rankedSecond, rankedFirst].sorted(by: WaiverClaim.teamOrder).map(\.id)
            == [rankedFirst.id, rankedSecond.id, oldestUnranked.id])

        // All three succeed; the roster order shows the order they were processed.
        let result = Waivers.process(
            claims: [oldestUnranked, rankedSecond, rankedFirst], order: [team.id],
            rosters: emptyRosters([team]), pool: pool, settings: settings
        )
        #expect(result.rosters[team.id]?.entries.map(\.playerID) == [players[2].id, players[1].id, players[0].id])
    }

    @Test("A failed claim moves on to the team's next claim in the same turn")
    func failedClaimFallsThrough() {
        let teams = makeTeams(2)
        let gone = freeAgent("Gone", school: outSchool)
        let backup = freeAgent("Backup")
        let pool = PlayerPool(players: [gone, backup], ncaaTeams: [school, outSchool])
        let first = claim(teams[0], adds: gone, minute: 0)
        let second = claim(teams[0], adds: backup, minute: 1)
        let rival = claim(teams[1], adds: backup)

        let result = Waivers.process(claims: [first, second, rival], order: [teams[0].id, teams[1].id], rosters: emptyRosters(teams), pool: pool, settings: settings)
        #expect(result.outcomes[first.id] == .failed(.playerEliminated))
        #expect(result.outcomes[second.id] == .awarded)
        #expect(result.outcomes[rival.id] == .failed(.playerAlreadyOwned))
    }

    @Test("Dropping a player makes room when no slot is open")
    func dropMakesRoom() {
        let team = makeTeams(1)[0]
        let rostered = (0..<6).map { freeAgent("R\($0)") }
        let target = freeAgent("Target")
        let pool = PlayerPool(players: rostered + [target], ncaaTeams: [school])
        // Everyone is a center: the C slot and all 5 bench spots are full, and a
        // center can't fill the empty PG/SG/SF/PF slots.
        var entries = [RosterEntry(playerID: rostered[0].id, slot: .starter(4))]
        entries += rostered[1...5].map { RosterEntry(playerID: $0.id, slot: .bench) }
        let roster = Roster(teamID: team.id, entries: entries)
        let rosters = [team.id: roster]

        let noDrop = claim(team, adds: target)
        let withDrop = claim(team, adds: target, drops: rostered[1], minute: 1)

        let result = Waivers.process(claims: [noDrop, withDrop], order: [team.id], rosters: rosters, pool: pool, settings: settings)
        #expect(result.outcomes[noDrop.id] == .failed(.noRosterSpot))
        #expect(result.outcomes[withDrop.id] == .awarded)
        let ids = result.rosters[team.id]?.entries.map(\.playerID) ?? []
        #expect(ids.contains(target.id))
        #expect(!ids.contains(rostered[1].id))
    }

    @Test("Dropping a starter for a player who can't play his spot moves a bench player up")
    func benchPlayerMovesUp() throws {
        let team = makeTeams(1)[0]
        // A full 10-player roster: 5 starters, 5 on the bench, with a PG on the bench.
        let starters: [Player] = LineupMode.strict.starterPositions.map { Player(name: $0.rawValue, ncaaTeamID: school.id, position: $0) }
        let benchGuard = Player(name: "Bench PG", ncaaTeamID: school.id, position: .pointGuard)
        let bench = [benchGuard] + (0..<4).map { Player(name: "Bench C\($0)", ncaaTeamID: school.id, position: .center) }
        let newCenter = freeAgent("New C")
        let pool = PlayerPool(players: starters + bench + [newCenter], ncaaTeams: [school])
        var entries = starters.enumerated().map { RosterEntry(playerID: $1.id, slot: .starter($0)) }
        entries += bench.map { RosterEntry(playerID: $0.id, slot: .bench) }
        var rosters = [team.id: Roster(teamID: team.id, entries: entries)]

        // Drop the starting PG and add a center.
        try Waivers.add(newCenter.id, dropping: starters[0].id, to: team.id, rosters: &rosters, pool: pool, settings: settings)

        let roster = try #require(rosters[team.id])
        #expect(roster.entries.first { $0.playerID == benchGuard.id }?.slot == .starter(0))
        #expect(roster.entries.first { $0.playerID == newCenter.id }?.slot == .bench)
        #expect(settings.validationErrors(for: roster, players: pool.players).isEmpty)
    }

    @Test("With nobody on the bench who can fill the open spot, the add still fails")
    func noBenchPlayerCanMoveUp() {
        let team = makeTeams(1)[0]
        let starters: [Player] = LineupMode.strict.starterPositions.map { Player(name: $0.rawValue, ncaaTeamID: school.id, position: $0) }
        let bench = (0..<5).map { Player(name: "Bench C\($0)", ncaaTeamID: school.id, position: .center) }
        let newCenter = freeAgent("New C")
        let pool = PlayerPool(players: starters + bench + [newCenter], ncaaTeams: [school])
        var entries = starters.enumerated().map { RosterEntry(playerID: $1.id, slot: .starter($0)) }
        entries += bench.map { RosterEntry(playerID: $0.id, slot: .bench) }
        var rosters = [team.id: Roster(teamID: team.id, entries: entries)]

        #expect(throws: WaiverFailure.noRosterSpot) {
            try Waivers.add(newCenter.id, dropping: starters[0].id, to: team.id, rosters: &rosters, pool: pool, settings: settings)
        }
    }

    @Test("A claim fails if its drop player is no longer on the roster")
    func dropNotOnRoster() {
        let team = makeTeams(1)[0]
        let target = freeAgent("Target")
        let stranger = freeAgent("Stranger")
        let pool = PlayerPool(players: [target, stranger], ncaaTeams: [school])
        let c = claim(team, adds: target, drops: stranger)

        let result = Waivers.process(claims: [c], order: [team.id], rosters: emptyRosters([team]), pool: pool, settings: settings)
        #expect(result.outcomes[c.id] == .failed(.dropPlayerNotOnRoster))
        #expect(result.rosters[team.id]?.entries.isEmpty == true)
    }

    @Test("Claims from teams outside the order fail")
    func unknownTeam() {
        let teams = makeTeams(2)
        let target = freeAgent("Target")
        let pool = PlayerPool(players: [target], ncaaTeams: [school])
        let c = claim(teams[1], adds: target)

        let result = Waivers.process(claims: [c], order: [teams[0].id], rosters: emptyRosters(teams), pool: pool, settings: settings)
        #expect(result.outcomes[c.id] == .failed(.unknownTeam))
    }
}
