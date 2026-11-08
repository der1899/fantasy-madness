import FantasyCore
import Foundation
import Testing
@testable import FantasyMadness

@MainActor
@Suite("Lineup editing")
struct LineupDraftTests {
    let positions: [Position] = [.pointGuard, .shootingGuard, .smallForward, .powerForward, .center]

    /// Five starters in order, then a bench of PG, SG (locked), C.
    func team(lockedStarter: Int? = nil) -> TeamDetailResponse {
        func player(_ name: String, _ position: Position, slot: Int?, locked: Bool = false) -> RosterPlayer {
            RosterPlayer(player: SampleData.player(name, position, school: "State", seed: 3, points: 10, projected: 50),
                         starterIndex: slot, isLocked: locked)
        }
        var players = positions.enumerated().map { index, position in
            player("Starter \(position.rawValue)", position, slot: index, locked: index == lockedStarter)
        }
        players += [player("Bench PG", .pointGuard, slot: nil), player("Bench SG", .shootingGuard, slot: nil, locked: true),
                    player("Bench C", .center, slot: nil)]
        return TeamDetailResponse(team: TeamResponse(id: UUID(), name: "Mine", ownerUserID: UUID(), draftPosition: 1),
                                  starterPositions: positions, players: players, openSpots: 2)
    }

    func id(_ name: String, in draft: LineupDraft) -> UUID {
        draft.players.first { $0.player.name == name }?.player.id ?? UUID()
    }

    @Test("Starts as loaded, with nothing changed")
    func loaded() {
        let draft = LineupDraft(team: team())
        #expect(draft.player(in: 0)?.player.name == "Starter PG")
        #expect(draft.bench.map(\.player.name) == ["Bench PG", "Bench SG", "Bench C"])
        #expect(!draft.hasChanges)
    }

    @Test("Candidates can play the slot, aren't locked, and aren't already there")
    func candidates() {
        let draft = LineupDraft(team: team())
        #expect(draft.candidates(for: 0).map(\.player.name) == ["Bench PG"])
        #expect(draft.candidates(for: 4).map(\.player.name) == ["Bench C"])
        #expect(draft.candidates(for: 1).isEmpty)  // the only bench SG is locked
        #expect(draft.candidates(for: 9).isEmpty)
    }

    @Test("Moving a bench player in sends the starter to the bench")
    func benchSwap() {
        var draft = LineupDraft(team: team())
        draft.move(id("Bench PG", in: draft), to: 0)
        #expect(draft.player(in: 0)?.player.name == "Bench PG")
        #expect(draft.bench.contains { $0.player.name == "Starter PG" })
        #expect(draft.hasChanges)
        draft.reset()
        #expect(!draft.hasChanges)
    }

    @Test("Moving between slots swaps when the other player fits, otherwise benches him")
    func slotSwap() {
        // Simple lineups (G, G, F, F, C): two guards can trade places.
        let simple: [Position] = [.guard, .guard, .forward, .forward, .center]
        var loaded = team()
        loaded.starterPositions = simple
        var draft = LineupDraft(team: loaded)
        draft.move(id("Starter SG", in: draft), to: 0)
        #expect(draft.player(in: 0)?.player.name == "Starter SG")
        #expect(draft.player(in: 1)?.player.name == "Starter PG")

        // A center can't play guard, so a guard moving into the C slot isn't allowed at all.
        #expect(!draft.candidates(for: 4).contains { $0.player.name == "Starter PG" })
    }

    @Test("Locked players never move and can't be displaced")
    func locks() {
        var draft = LineupDraft(team: team(lockedStarter: 0))
        #expect(draft.candidates(for: 0).isEmpty)
        draft.move(id("Bench PG", in: draft), to: 0)
        draft.moveToBench(id("Starter PG", in: draft))
        #expect(!draft.hasChanges)
    }

    @Test("The request lists every player with his slot")
    func request() {
        var draft = LineupDraft(team: team())
        draft.moveToBench(id("Starter C", in: draft))
        let entries = Dictionary(uniqueKeysWithValues: draft.request.entries.map { ($0.playerID, $0.starterIndex) })
        #expect(entries.count == 8)
        #expect(entries[id("Starter C", in: draft)] == .some(nil))
        #expect(entries[id("Starter PG", in: draft)] == 0)
    }

    @Test("FantasyCore's rules flag a bench that's too big")
    func problems() {
        var settings = LeagueSettings.defaults(teamCount: 4)
        settings.rosterSize = 8  // 5 starters, 3 bench
        var draft = LineupDraft(team: team())
        #expect(draft.problems(settings: settings, teamID: UUID()).isEmpty)
        draft.moveToBench(id("Starter C", in: draft))
        #expect(draft.problems(settings: settings, teamID: UUID()) == [RosterError.tooManyBench(count: 4, maximum: 3).message])
    }
}
