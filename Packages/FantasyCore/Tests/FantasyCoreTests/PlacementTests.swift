import Foundation
import Testing
@testable import FantasyCore

@Suite("Roster placement (RULES.md §4, §7)")
struct PlacementTests {
    let school = UUID()

    /// 10 players: 5 starters (PG, SG, SF, PF, C) and 5 bench.
    var strict: LeagueSettings {
        var settings = LeagueSettings.defaults(teamCount: 8)
        settings.lineupMode = .strict
        settings.rosterSize = 10
        return settings
    }

    func player(_ position: Position) -> Player {
        Player(name: position.rawValue, ncaaTeamID: school, position: position)
    }

    /// A roster with these starter slots filled and `bench` players on the bench.
    func roster(starters: [Int], bench: Int) -> Roster {
        var roster = Roster(teamID: UUID())
        roster.entries = starters.map { RosterEntry(playerID: UUID(), slot: .starter($0)) }
            + (0..<bench).map { _ in RosterEntry(playerID: UUID(), slot: .bench) }
        return roster
    }

    @Test("While the bench has room, any position fits")
    func benchOpen() {
        let roster = roster(starters: [0, 1, 2, 3, 4], bench: 4)
        #expect(strict.openPositions(in: roster) == nil)
        for position in Position.allCases {
            #expect(strict.canPlace(player(position), in: roster))
        }
    }

    @Test("With a full bench, only the open starter positions fit")
    func benchFull() {
        // 9 of 10 drafted, no center: only centers can be drafted.
        let roster = roster(starters: [0, 1, 2, 3], bench: 5)
        #expect(strict.openPositions(in: roster) == [.center])
        #expect(strict.canPlace(player(.center), in: roster))
        #expect(!strict.canPlace(player(.pointGuard), in: roster))
        #expect(!strict.canPlace(player(.forward), in: roster))
    }

    @Test("Generic G and F listings fit the specific slots they can fill")
    func genericListings() {
        let roster = roster(starters: [0, 2, 3, 4], bench: 5)
        #expect(strict.openPositions(in: roster) == [.shootingGuard])
        #expect(strict.canPlace(player(.guard), in: roster))
        #expect(strict.canPlace(player(.shootingGuard), in: roster))
        #expect(!strict.canPlace(player(.pointGuard), in: roster))
    }

    @Test("Simple lineups list a repeated open position once")
    func simpleRepeats() {
        var settings = strict
        settings.lineupMode = .simple
        // Slots G, G, F, F, C; both G slots open.
        let roster = roster(starters: [2, 3, 4], bench: 5)
        #expect(settings.openPositions(in: roster) == [.guard])
        #expect(settings.canPlace(player(.pointGuard), in: roster))
        #expect(!settings.canPlace(player(.center), in: roster))
    }

    @Test("A full roster has no open positions")
    func full() {
        let roster = roster(starters: [0, 1, 2, 3, 4], bench: 5)
        #expect(strict.openPositions(in: roster) == [])
        for position in Position.allCases {
            #expect(!strict.canPlace(player(position), in: roster))
        }
    }

    @Test("An empty roster takes anyone")
    func empty() {
        #expect(strict.openPositions(in: Roster(teamID: UUID())) == nil)
        #expect(strict.canPlace(player(.center), in: Roster(teamID: UUID())))
    }
}
