import Testing
@testable import FantasyCore

@Suite("Position eligibility (RULES.md §2)")
struct PositionTests {
    @Test("A player can always fill their own position", arguments: Position.allCases)
    func samePosition(position: Position) {
        #expect(position.canFill(position))
    }

    @Test("G fills PG and SG; F fills SF and PF")
    func genericFillsSpecific() {
        #expect(Position.guard.canFill(.pointGuard))
        #expect(Position.guard.canFill(.shootingGuard))
        #expect(Position.forward.canFill(.smallForward))
        #expect(Position.forward.canFill(.powerForward))
    }

    @Test("Specific positions fill simple-mode G and F slots")
    func specificFillsGeneric() {
        #expect(Position.pointGuard.canFill(.guard))
        #expect(Position.shootingGuard.canFill(.guard))
        #expect(Position.smallForward.canFill(.forward))
        #expect(Position.powerForward.canFill(.forward))
    }

    @Test("Specific positions don't swap within a family")
    func noSwapWithinFamily() {
        #expect(!Position.pointGuard.canFill(.shootingGuard))
        #expect(!Position.smallForward.canFill(.powerForward))
    }

    @Test("Positions don't cross families")
    func noCrossFamily() {
        #expect(!Position.guard.canFill(.forward))
        #expect(!Position.guard.canFill(.center))
        #expect(!Position.forward.canFill(.center))
        #expect(!Position.center.canFill(.forward))
        #expect(!Position.center.canFill(.pointGuard))
    }

    @Test("Lineup modes have the documented starting slots")
    func lineupModes() {
        #expect(LineupMode.strict.starterPositions == [.pointGuard, .shootingGuard, .smallForward, .powerForward, .center])
        #expect(LineupMode.simple.starterPositions == [.guard, .guard, .forward, .forward, .center])
    }
}
