import Foundation
import Testing
@testable import FantasyCore

@Suite("Roster validation (RULES.md §2)")
struct RosterValidationTests {
    let school = UUID()
    let settings = LeagueSettings.defaults(teamCount: 8)

    func player(_ position: Position) -> Player {
        Player(name: position.rawValue, ncaaTeamID: school, position: position)
    }

    func lookup(_ players: [Player]) -> [UUID: Player] {
        Dictionary(uniqueKeysWithValues: players.map { ($0.id, $0) })
    }

    @Test("A full strict lineup with a full bench is valid")
    func fullStrictRoster() {
        let starters = LineupMode.strict.starterPositions.map(player)
        let bench = (0..<5).map { _ in player(.center) }
        var entries = starters.enumerated().map { RosterEntry(playerID: $1.id, slot: .starter($0)) }
        entries += bench.map { RosterEntry(playerID: $0.id, slot: .bench) }

        let roster = Roster(teamID: UUID(), entries: entries)
        #expect(settings.validationErrors(for: roster, players: lookup(starters + bench)).isEmpty)
    }

    @Test("Empty slots are allowed")
    func emptyRoster() {
        let pg = player(.pointGuard)
        let roster = Roster(teamID: UUID(), entries: [RosterEntry(playerID: pg.id, slot: .starter(0))])
        #expect(settings.validationErrors(for: roster, players: lookup([pg])).isEmpty)
        #expect(settings.validationErrors(for: Roster(teamID: UUID()), players: [:]).isEmpty)
    }

    @Test("Simple mode accepts G players and PG/SG players in G slots")
    func simpleMode() {
        var simple = settings
        simple.lineupMode = .simple
        let players = [player(.guard), player(.shootingGuard), player(.forward), player(.powerForward), player(.center)]
        let entries = players.enumerated().map { RosterEntry(playerID: $1.id, slot: .starter($0)) }
        let roster = Roster(teamID: UUID(), entries: entries)
        #expect(simple.validationErrors(for: roster, players: lookup(players)).isEmpty)
    }

    @Test("A player can't start in a slot they aren't eligible for")
    func ineligibleStarter() {
        let center = player(.center)
        let roster = Roster(teamID: UUID(), entries: [RosterEntry(playerID: center.id, slot: .starter(0))])
        #expect(settings.validationErrors(for: roster, players: lookup([center]))
            == [.ineligibleForSlot(playerID: center.id, slot: .pointGuard)])
    }

    @Test("Any position can sit on the bench")
    func anyPositionOnBench() {
        let players = Position.allCases.prefix(5).map(player)
        let roster = Roster(teamID: UUID(), entries: players.map { RosterEntry(playerID: $0.id, slot: .bench) })
        #expect(settings.validationErrors(for: roster, players: lookup(players)).isEmpty)
    }

    @Test("Too many players or too many on the bench are rejected")
    func tooManyPlayers() {
        let players = (0..<11).map { _ in player(.center) }
        let roster = Roster(teamID: UUID(), entries: players.map { RosterEntry(playerID: $0.id, slot: .bench) })
        let errors = settings.validationErrors(for: roster, players: lookup(players))
        #expect(errors.contains(.tooManyPlayers(count: 11, maximum: 10)))
        #expect(errors.contains(.tooManyBench(count: 11, maximum: 5)))
    }

    @Test("Two players can't fill the same starter slot")
    func slotFilledTwice() {
        let a = player(.pointGuard)
        let b = player(.pointGuard)
        let roster = Roster(teamID: UUID(), entries: [
            RosterEntry(playerID: a.id, slot: .starter(0)),
            RosterEntry(playerID: b.id, slot: .starter(0)),
        ])
        #expect(settings.validationErrors(for: roster, players: lookup([a, b])) == [.starterSlotFilledTwice(0)])
    }

    @Test("Out-of-range slots, duplicate players, and unknown players are rejected")
    func malformedRoster() {
        let pg = player(.pointGuard)
        let unknownID = UUID()
        let roster = Roster(teamID: UUID(), entries: [
            RosterEntry(playerID: pg.id, slot: .starter(7)),
            RosterEntry(playerID: pg.id, slot: .bench),
            RosterEntry(playerID: unknownID, slot: .bench),
        ])
        let errors = settings.validationErrors(for: roster, players: lookup([pg]))
        #expect(errors.contains(.invalidStarterSlot(7)))
        #expect(errors.contains(.duplicatePlayer(pg.id)))
        #expect(errors.contains(.unknownPlayer(unknownID)))
    }
}
