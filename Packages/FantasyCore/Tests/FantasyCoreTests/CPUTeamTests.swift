import Foundation
import Testing
@testable import FantasyCore

@Suite("CPU teams (RULES.md §10)")
struct CPUTeamTests {
    let settings = LeagueSettings.defaults(teamCount: 8)
    let school = NCAATeam(name: "School", seed: 2, region: "East")
    let rival = NCAATeam(name: "Rival", seed: 7, region: "East")
    let outSchool = NCAATeam(name: "Out", seed: 3, region: "West", isEliminated: true)
    let noon = Date(timeIntervalSince1970: 1_000_000)

    func player(_ name: String, _ position: Position, points: Decimal, school: NCAATeam? = nil) -> Player {
        Player(name: name, ncaaTeamID: (school ?? self.school).id, position: position, seasonAverages: SeasonAverages(points: points))
    }

    var noGames: TournamentSchedule { TournamentSchedule(games: []) }

    func slot(of playerID: UUID, in roster: Roster) -> RosterSlot? {
        roster.entries.first { $0.playerID == playerID }?.slot
    }

    @Test("Starts the highest-projected eligible players")
    func bestLineup() {
        let weakPG = player("Weak PG", .pointGuard, points: 2)
        let strongPG = player("Strong PG", .pointGuard, points: 20)
        let center = player("C", .center, points: 10)
        let pool = PlayerPool(players: [weakPG, strongPG, center], ncaaTeams: [school])
        let roster = Roster(teamID: UUID(), entries: [
            RosterEntry(playerID: weakPG.id, slot: .starter(0)),
            RosterEntry(playerID: strongPG.id, slot: .bench),
            RosterEntry(playerID: center.id, slot: .bench),
        ])

        let lineup = settings.cpuLineup(for: roster, pool: pool, schedule: noGames, at: noon)
        #expect(slot(of: strongPG.id, in: lineup) == .starter(0))
        #expect(slot(of: center.id, in: lineup) == .starter(4))
        #expect(slot(of: weakPG.id, in: lineup) == .bench)
        #expect(settings.validationErrors(for: lineup, players: pool.players).isEmpty)
    }

    @Test("Uses a generic G where it scores most in simple mode")
    func simpleModeSearch() {
        var simple = settings
        simple.lineupMode = .simple
        let players = [
            player("G1", .guard, points: 9), player("PG", .pointGuard, points: 8), player("SG", .shootingGuard, points: 7),
        ]
        let pool = PlayerPool(players: players, ncaaTeams: [school])
        let roster = Roster(teamID: UUID(), entries: players.map { RosterEntry(playerID: $0.id, slot: .bench) })

        let lineup = simple.cpuLineup(for: roster, pool: pool, schedule: noGames, at: noon)
        let starters = Set(lineup.entries.filter(\.slot.isStarter).map(\.playerID))
        #expect(starters == [players[0].id, players[1].id])
    }

    @Test("Locked players stay put, and their slots aren't reassigned")
    func respectsLocks() {
        let game = Game(round: .roundOf64, firstTeamID: rival.id, secondTeamID: UUID(), tipOff: noon.addingTimeInterval(-60), status: .inProgress)
        let schedule = TournamentSchedule(games: [game])
        let lockedBenchStar = player("Locked star", .pointGuard, points: 50, school: rival)
        let starter = player("Starter", .pointGuard, points: 5)
        let pool = PlayerPool(players: [lockedBenchStar, starter], ncaaTeams: [school, rival])
        let roster = Roster(teamID: UUID(), entries: [
            RosterEntry(playerID: lockedBenchStar.id, slot: .bench),
            RosterEntry(playerID: starter.id, slot: .starter(0)),
        ])

        let lineup = settings.cpuLineup(for: roster, pool: pool, schedule: schedule, at: noon)
        #expect(slot(of: lockedBenchStar.id, in: lineup) == .bench)
        #expect(slot(of: starter.id, in: lineup) == .starter(0))
        #expect(schedule.lockViolations(from: roster, to: lineup, pool: pool, at: noon, settings: settings).isEmpty)
    }

    @Test("Eliminated players are benched in favor of live ones")
    func benchesEliminated() {
        let gone = player("Gone", .center, points: 50, school: outSchool)
        let alive = player("Alive", .center, points: 1)
        let pool = PlayerPool(players: [gone, alive], ncaaTeams: [school, outSchool])
        let roster = Roster(teamID: UUID(), entries: [
            RosterEntry(playerID: gone.id, slot: .starter(4)),
            RosterEntry(playerID: alive.id, slot: .bench),
        ])

        let lineup = settings.cpuLineup(for: roster, pool: pool, schedule: noGames, at: noon)
        #expect(slot(of: alive.id, in: lineup) == .starter(4))
        #expect(slot(of: gone.id, in: lineup) == .bench)
    }

    @Test("Drops eliminated players, but not while they're locked")
    func dropsEliminated() {
        // Both schools are out; the "locked" one's last game is still in progress.
        let lockedOut = NCAATeam(name: "Locked out", seed: 6, region: "West", isEliminated: true)
        let game = Game(round: .roundOf64, firstTeamID: lockedOut.id, secondTeamID: UUID(), tipOff: noon.addingTimeInterval(-60), status: .inProgress)
        let gone = player("Gone", .center, points: 50, school: outSchool)
        let lockedGone = player("Locked gone", .center, points: 50, school: lockedOut)
        let alive = player("Alive", .center, points: 1)
        let pool = PlayerPool(players: [gone, lockedGone, alive], ncaaTeams: [school, outSchool, lockedOut])
        let roster = Roster(teamID: UUID(), entries: [gone, lockedGone, alive].map { RosterEntry(playerID: $0.id, slot: .bench) })

        let result = settings.cpuDropEliminated(from: roster, pool: pool, schedule: TournamentSchedule(games: [game]), at: noon)
        #expect(result.entries.map(\.playerID) == [lockedGone.id, alive.id])
    }

    @Test("Claims the best available live players who fit, 3 per open spot, ranked")
    func claims() {
        // A 6-player roster (5 starters, 1 bench) with 4 players: PG, SG, C
        // starting and a bench player. 2 open spots: the SF and PF slots.
        let small = LeagueSettings(teamCount: 20, rosterSize: 6)
        let rostered = [player("PG", .pointGuard, points: 1), player("SG", .shootingGuard, points: 1),
                        player("C", .center, points: 1), player("Bench", .center, points: 1)]
        let roster = Roster(teamID: UUID(), entries: [
            RosterEntry(playerID: rostered[0].id, slot: .starter(0)),
            RosterEntry(playerID: rostered[1].id, slot: .starter(1)),
            RosterEntry(playerID: rostered[2].id, slot: .starter(4)),
            RosterEntry(playerID: rostered[3].id, slot: .bench),
        ])
        let forwards = (1...10).map { player("F \($0)", .forward, points: Decimal($0)) }
        let centerFA = player("C FA", .center, points: 99)  // no slot for another center
        let gone = player("Gone", .forward, points: 100, school: outSchool)
        let pool = PlayerPool(players: rostered + forwards + [centerFA, gone], ncaaTeams: [school, outSchool])

        let claims = small.cpuClaims(for: roster, available: forwards + [centerFA, gone], pool: pool, schedule: noGames, submittedAt: noon)
        #expect(claims.map(\.addPlayerID) == forwards.reversed().prefix(6).map(\.id))
        #expect(claims.map(\.rank) == Array(1...6))
    }

    @Test("A full roster makes no claims")
    func fullRosterNoClaims() {
        let small = LeagueSettings(teamCount: 20, rosterSize: 5)
        let roster = Roster(teamID: UUID(), entries: (0..<5).map { RosterEntry(playerID: UUID(), slot: .starter($0)) })
        let fa = player("FA", .center, points: 10)
        #expect(small.cpuClaims(for: roster, available: [fa], pool: PlayerPool(players: [fa], ncaaTeams: [school]), schedule: noGames, submittedAt: noon).isEmpty)
    }
}
