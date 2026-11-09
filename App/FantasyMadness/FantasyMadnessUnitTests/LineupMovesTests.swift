import FantasyCore
import Foundation
import Testing
@testable import FantasyMadness

@MainActor
@Suite("Lineup moves from position badges")
struct LineupMovesTests {
    let positions: [Position] = [.pointGuard, .shootingGuard, .smallForward, .powerForward, .center]
    let teamID = UUID()

    /// Five starters in order, then a bench of PG, SG (locked), C.
    func team(lockedStarter: Int? = nil, without: String? = nil) -> TeamDetailResponse {
        func player(_ name: String, _ position: Position, slot: Int?, locked: Bool = false) -> RosterPlayer {
            RosterPlayer(player: SampleData.player(name, position, school: "State", seed: 3, points: 10, projected: 50),
                         starterIndex: slot, isLocked: locked)
        }
        var players = positions.enumerated().map { index, position in
            player("Starter \(position.rawValue)", position, slot: index, locked: index == lockedStarter)
        }
        players += [player("Bench PG", .pointGuard, slot: nil), player("Bench SG", .shootingGuard, slot: nil, locked: true),
                    player("Bench C", .center, slot: nil)]
        players.removeAll { $0.player.name == without }
        return TeamDetailResponse(team: TeamResponse(id: teamID, name: "Mine", ownerUserID: UUID(), draftPosition: 1),
                                  starterPositions: positions, players: players, openSpots: 2)
    }

    /// `rosterSize` 8 makes the three-player bench full.
    func settings(rosterSize: Int) -> LeagueSettings {
        var settings = LeagueSettings.defaults(teamCount: 4)
        settings.rosterSize = rosterSize
        return settings
    }

    func id(_ name: String, in lineup: LineupDraft) -> UUID {
        lineup.players.first { $0.player.name == name }?.player.id ?? UUID()
    }

    func titles(_ name: String, _ team: TeamDetailResponse, rosterSize: Int) -> [String] {
        let lineup = LineupDraft(team: team)
        return lineup.moves(for: id(name, in: lineup), settings: settings(rosterSize: rosterSize), teamID: teamID).map(\.title)
    }

    @Test("With a full bench, a starter can only swap; there's no room to bench him")
    func fullBench() {
        #expect(titles("Starter C", team(), rosterSize: 8) == ["Swap with Bench C (C)"])
        #expect(titles("Starter PG", team(), rosterSize: 8) == ["Swap with Bench PG (PG)"])
    }

    @Test("With room on the bench, a starter can also go to the bench")
    func roomOnBench() {
        #expect(titles("Starter C", team(), rosterSize: 10) == ["Swap with Bench C (C)", "Move to Bench"])
    }

    @Test("A bench player starts in the slots he can play, replacing whoever's there")
    func benchPlayer() {
        #expect(titles("Bench PG", team(), rosterSize: 8) == ["Start at PG, replacing Starter PG"])
    }

    @Test("Locked players have no moves and can't be replaced")
    func locks() {
        #expect(titles("Bench SG", team(), rosterSize: 10).isEmpty)
        #expect(titles("Starter PG", team(lockedStarter: 0), rosterSize: 10).isEmpty)
        #expect(titles("Bench PG", team(lockedStarter: 0), rosterSize: 10).isEmpty)
    }

    @Test("An empty slot offers the bench players who can play it")
    func emptySlot() {
        let lineup = LineupDraft(team: team(without: "Starter C"))
        let moves = lineup.moves(intoEmpty: 4, settings: settings(rosterSize: 8), teamID: teamID)
        #expect(moves.map(\.title) == ["Start Bench C (C)"])
        #expect(moves.first?.lineup.player(in: 4)?.player.name == "Bench C")
        #expect(lineup.moves(intoEmpty: 0, settings: settings(rosterSize: 8), teamID: teamID).isEmpty)
    }

    @Test("Badges with no moves say why")
    func noMovesMessages() {
        let lineup = LineupDraft(team: team())
        let full = settings(rosterSize: 8)
        // No SF on the bench, and no room to bench the starter.
        #expect(lineup.moves(for: id("Starter SF", in: lineup), settings: full, teamID: teamID).isEmpty)
        #expect(lineup.noMovesMessage(for: id("Starter SF", in: lineup)) == "No bench player can play SF.")
        // The only bench SG is locked.
        #expect(lineup.moves(for: id("Starter SG", in: lineup), settings: full, teamID: teamID).isEmpty)
        #expect(lineup.noMovesMessage(for: id("Starter SG", in: lineup)) == "The bench players who can play SG are locked.")
        #expect(lineup.noMovesMessage(for: id("Bench SG", in: lineup)) == "Locked until the round ends.")

        let lockedPG = LineupDraft(team: team(lockedStarter: 0))
        #expect(lockedPG.noMovesMessage(for: id("Bench PG", in: lockedPG)) == "The starters he could replace are locked.")

        let emptySF = LineupDraft(team: team(without: "Starter SF"))
        #expect(emptySF.moves(intoEmpty: 2, settings: full, teamID: teamID).isEmpty)
        #expect(emptySF.noMovesMessage(intoEmpty: 2) == "No bench player can play SF.")
    }

    @Test("A move's lineup shows on the roster before the server answers")
    func applied() throws {
        let team = team()
        let lineup = LineupDraft(team: team)
        let move = try #require(lineup.moves(for: id("Starter C", in: lineup), settings: settings(rosterSize: 8), teamID: teamID).first)
        let shown = move.lineup.applied(to: team)
        #expect(shown.players.first { $0.player.name == "Bench C" }?.starterIndex == 4)
        #expect(shown.players.first { $0.player.name == "Starter C" }?.starterIndex == nil)
    }
}
