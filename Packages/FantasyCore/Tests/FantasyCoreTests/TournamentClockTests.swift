import Foundation
import Synchronization
import Testing
@testable import FantasyCore

/// A wall clock the test moves by hand.
final class FakeWall: Sendable {
    private let time = Mutex(Date(timeIntervalSince1970: 1_000_000))

    var now: Date { time.withLock { $0 } }

    func pass(_ seconds: TimeInterval) {
        time.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}

@Suite("Tournament clock")
struct TournamentClockTests {
    let start = Date(timeIntervalSince1970: 0)

    @Test("Speed 60 turns one real minute into one tournament hour")
    func speedUp() {
        let wall = FakeWall()
        let clock = SimulatedClock(start: start, speed: 60, wallClock: { wall.now })
        wall.pass(60)
        #expect(clock.now == start.addingTimeInterval(3600))
    }

    @Test("Changing speed keeps the time already passed")
    func changeSpeed() {
        let wall = FakeWall()
        let clock = SimulatedClock(start: start, speed: 10, wallClock: { wall.now })
        wall.pass(10)                      // +100s at speed 10
        clock.setSpeed(1)
        wall.pass(10)                      // +10s at speed 1
        #expect(clock.now == start.addingTimeInterval(110))
        #expect(clock.speed == 1)
    }

    @Test("A paused clock only moves with advance(to:), and never backward")
    func pausedAndAdvance() {
        let wall = FakeWall()
        let clock = SimulatedClock(start: start, speed: 0, wallClock: { wall.now })
        wall.pass(500)
        #expect(clock.now == start)

        clock.advance(to: start.addingTimeInterval(7200))
        #expect(clock.now == start.addingTimeInterval(7200))
        clock.advance(to: start)
        #expect(clock.now == start.addingTimeInterval(7200))
    }

    @Test("Reset sets the time and speed outright, even backward")
    func reset() {
        let wall = FakeWall()
        let clock = SimulatedClock(start: start.addingTimeInterval(9000), speed: 5, wallClock: { wall.now })
        clock.reset(to: start, speed: 0)
        wall.pass(100)
        #expect(clock.now == start)
        #expect(clock.speed == 0)
    }

    @Test("Negative speeds pause the clock")
    func negativeSpeed() {
        let wall = FakeWall()
        let clock = SimulatedClock(start: start, speed: -5, wallClock: { wall.now })
        wall.pass(100)
        #expect(clock.now == start)
        #expect(clock.speed == 0)
    }
}
