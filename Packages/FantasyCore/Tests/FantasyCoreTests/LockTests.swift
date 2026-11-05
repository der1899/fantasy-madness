import Foundation
import Testing
@testable import FantasyCore

@Suite("Player locks (RULES.md §6)")
struct LockTests {
    let eastern = TournamentSchedule.timeZone
    let settings = LeagueSettings.defaults(teamCount: 8)

    let schoolA = NCAATeam(name: "A", seed: 1, region: "East")
    let schoolB = NCAATeam(name: "B", seed: 16, region: "East")
    let schoolC = NCAATeam(name: "C", seed: 8, region: "East")
    let schoolD = NCAATeam(name: "D", seed: 9, region: "East")

    /// A date on March `day` at `hour`:`minute` Eastern.
    func march(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = eastern
        return calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute))!
    }

    /// Round of 64: A vs B at noon, C vs D at 3 PM on March 18.
    func schedule(earlyEnd: Date? = nil, lateEnd: Date? = nil) -> TournamentSchedule {
        let early = Game(
            round: .roundOf64, firstTeamID: schoolA.id, secondTeamID: schoolB.id, tipOff: march(18, 12),
            status: earlyEnd == nil ? .inProgress : .final, endedAt: earlyEnd
        )
        let late = Game(
            round: .roundOf64, firstTeamID: schoolC.id, secondTeamID: schoolD.id, tipOff: march(18, 15),
            status: lateEnd == nil ? .scheduled : .final, endedAt: lateEnd
        )
        return TournamentSchedule(games: [early, late])
    }

    // MARK: isLocked

    @Test("A player locks at their own game's tip-off")
    func locksAtTipOff() {
        let s = schedule()
        #expect(!s.isLocked(ncaaTeamID: schoolA.id, at: march(18, 11, 59), settings: settings))
        #expect(s.isLocked(ncaaTeamID: schoolA.id, at: march(18, 12), settings: settings))
        #expect(!s.isLocked(ncaaTeamID: schoolC.id, at: march(18, 13), settings: settings))
    }

    @Test("A player stays locked after their game ends, until the round's last game ends")
    func lockedUntilRoundEnds() {
        let s = schedule(earlyEnd: march(18, 14))
        #expect(s.isLocked(ncaaTeamID: schoolA.id, at: march(18, 16), settings: settings))
        #expect(s.unlockTime(for: .roundOf64, settings: settings) == nil)
    }

    @Test("Everyone unlocks when the round's last game ends")
    func unlocksAtRoundEnd() {
        let s = schedule(earlyEnd: march(18, 14), lateEnd: march(18, 17))
        #expect(s.unlockTime(for: .roundOf64, settings: settings) == march(18, 17))
        #expect(s.isLocked(ncaaTeamID: schoolA.id, at: march(18, 16, 59), settings: settings))
        #expect(!s.isLocked(ncaaTeamID: schoolA.id, at: march(18, 17), settings: settings))
        #expect(!s.isLocked(ncaaTeamID: schoolC.id, at: march(18, 17), settings: settings))
    }

    @Test("With the delay setting on, players unlock at midnight after the last game")
    func midnightDelay() {
        var delayed = settings
        delayed.delaysUnlockUntilMidnight = true
        let s = schedule(earlyEnd: march(18, 14), lateEnd: march(18, 23))

        #expect(s.unlockTime(for: .roundOf64, settings: delayed) == march(19, 0))
        #expect(s.isLocked(ncaaTeamID: schoolA.id, at: march(18, 23, 30), settings: delayed))
        #expect(!s.isLocked(ncaaTeamID: schoolA.id, at: march(19, 0), settings: delayed))
    }

    @Test("First Four games don't lock players when they don't count")
    func firstFourNotCounted() {
        let game = Game(round: .firstFour, firstTeamID: schoolA.id, secondTeamID: schoolB.id, tipOff: march(16, 18), status: .inProgress)
        let s = TournamentSchedule(games: [game])
        var noFirstFour = settings
        noFirstFour.countsFirstFour = false

        #expect(s.isLocked(ncaaTeamID: schoolA.id, at: march(16, 19), settings: settings))
        #expect(!s.isLocked(ncaaTeamID: schoolA.id, at: march(16, 19), settings: noFirstFour))
    }

    // MARK: Roster changes

    struct Fixture {
        let lockedStarter: Player
        let lockedBench: Player
        let openPlayer: Player
        let lockedFreeAgent: Player
        let pool: PlayerPool
        let roster: Roster

        init(_ test: LockTests, eliminateA: Bool = false) {
            var a = test.schoolA
            a.isEliminated = eliminateA
            lockedStarter = Player(name: "Locked starter", ncaaTeamID: a.id, position: .center)
            lockedBench = Player(name: "Locked bench", ncaaTeamID: a.id, position: .guard)
            openPlayer = Player(name: "Open", ncaaTeamID: test.schoolC.id, position: .pointGuard)
            lockedFreeAgent = Player(name: "Locked FA", ncaaTeamID: test.schoolB.id, position: .forward)
            pool = PlayerPool(players: [lockedStarter, lockedBench, openPlayer, lockedFreeAgent], ncaaTeams: [a, test.schoolB, test.schoolC, test.schoolD])
            roster = Roster(teamID: UUID(), entries: [
                RosterEntry(playerID: lockedStarter.id, slot: .starter(4)),
                RosterEntry(playerID: lockedBench.id, slot: .bench),
                RosterEntry(playerID: openPlayer.id, slot: .bench),
            ])
        }
    }

    /// 1 PM on March 18: A vs B has tipped off; C vs D hasn't.
    var duringEarlyGame: Date { march(18, 13) }

    @Test("Unlocked players can be moved")
    func moveUnlocked() {
        let f = Fixture(self)
        var new = f.roster
        new.entries[2].slot = .starter(0)
        #expect(schedule().lockViolations(from: f.roster, to: new, pool: f.pool, at: duringEarlyGame, settings: settings).isEmpty)
    }

    @Test("Locked players can't be benched, started, or dropped")
    func moveLocked() {
        let f = Fixture(self)
        var benched = f.roster
        benched.entries[0].slot = .bench
        var started = f.roster
        started.entries[1].slot = .starter(0)
        var dropped = f.roster
        dropped.entries.remove(at: 0)

        let s = schedule()
        for new in [benched, started, dropped] {
            #expect(s.lockViolations(from: f.roster, to: new, pool: f.pool, at: duringEarlyGame, settings: settings)
                == [.playerLocked(new == started ? f.lockedBench.id : f.lockedStarter.id)])
        }
    }

    @Test("A free agent whose game has started can't be added")
    func addLockedFreeAgent() {
        let f = Fixture(self)
        var new = f.roster
        new.entries.append(RosterEntry(playerID: f.lockedFreeAgent.id, slot: .bench))
        #expect(schedule().lockViolations(from: f.roster, to: new, pool: f.pool, at: duringEarlyGame, settings: settings)
            == [.playerLocked(f.lockedFreeAgent.id)])
    }

    @Test("Eliminated players can't be dropped while locked (RULES.md §8)")
    func dropEliminatedWhileLocked() {
        let f = Fixture(self, eliminateA: true)
        var new = f.roster
        new.entries.remove(at: 0)
        #expect(schedule().lockViolations(from: f.roster, to: new, pool: f.pool, at: duringEarlyGame, settings: settings)
            == [.playerLocked(f.lockedStarter.id)])
    }

    @Test("Eliminated players can be dropped once the round unlocks")
    func dropEliminatedAfterUnlock() {
        let f = Fixture(self, eliminateA: true)
        var new = f.roster
        new.entries.remove(at: 0)
        let finished = schedule(earlyEnd: march(18, 14), lateEnd: march(18, 17))
        #expect(finished.lockViolations(from: f.roster, to: new, pool: f.pool, at: march(18, 18), settings: settings).isEmpty)
    }

    @Test("Eliminated players can't be moved between slots while locked")
    func moveEliminatedWhileLocked() {
        let f = Fixture(self, eliminateA: true)
        var new = f.roster
        new.entries[0].slot = .bench
        #expect(schedule().lockViolations(from: f.roster, to: new, pool: f.pool, at: duringEarlyGame, settings: settings)
            == [.playerLocked(f.lockedStarter.id)])
    }

    // MARK: Snapshots

    @Test("Tip-off snapshots record only that game's players, with their slot")
    func snapshots() {
        let f = Fixture(self)
        let game = schedule().games[0]
        let snapshots = game.lineupSnapshots(rosters: [f.roster], pool: f.pool)

        #expect(Set(snapshots) == [
            LineupSnapshot(fantasyTeamID: f.roster.teamID, playerID: f.lockedStarter.id, gameID: game.id, isStarter: true),
            LineupSnapshot(fantasyTeamID: f.roster.teamID, playerID: f.lockedBench.id, gameID: game.id, isStarter: false),
        ])
    }
}
