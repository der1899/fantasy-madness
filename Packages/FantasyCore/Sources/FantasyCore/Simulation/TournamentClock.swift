import Foundation
import Synchronization

/// What time it is in the tournament. The server reads this instead of
/// `Date()` so a simulated tournament can run faster than real time.
public protocol TournamentClock: Sendable {
    var now: Date { get }
}

/// Real wall-clock time.
public struct WallClock: TournamentClock {
    public init() {}

    public var now: Date { Date() }
}

/// Tournament time that runs at a chosen speed, or jumps forward on demand.
///
/// At speed 60, one real minute is one tournament hour. At speed 0 the clock
/// is paused and only moves with `advance(to:)`.
public final class SimulatedClock: TournamentClock {
    private struct State {
        /// Tournament time at the moment `anchorWall` was taken.
        var anchorTime: Date
        var anchorWall: Date
        var speed: Double
    }

    private let state: Mutex<State>
    private let wallClock: @Sendable () -> Date

    /// - Parameter wallClock: Where real time comes from. Tests pass a fake.
    public init(start: Date, speed: Double = 1, wallClock: @escaping @Sendable () -> Date = { Date() }) {
        self.wallClock = wallClock
        self.state = Mutex(State(anchorTime: start, anchorWall: wallClock(), speed: max(speed, 0)))
    }

    public var now: Date {
        let wall = wallClock()
        return state.withLock { Self.time(in: $0, wall: wall) }
    }

    public var speed: Double {
        state.withLock(\.speed)
    }

    /// Changes speed from now on. Negative speeds are treated as 0 (paused).
    public func setSpeed(_ speed: Double) {
        let wall = wallClock()
        state.withLock { state in
            state.anchorTime = Self.time(in: state, wall: wall)
            state.anchorWall = wall
            state.speed = max(speed, 0)
        }
    }

    /// Jumps forward to `date`. Dates in the past are ignored; the clock never
    /// runs backward.
    public func advance(to date: Date) {
        let wall = wallClock()
        state.withLock { state in
            state.anchorTime = max(Self.time(in: state, wall: wall), date)
            state.anchorWall = wall
        }
    }

    /// Sets the time and speed outright, even backward. For loading a new
    /// tournament or restoring a saved one.
    public func reset(to date: Date, speed: Double) {
        let wall = wallClock()
        state.withLock { state in
            state.anchorTime = date
            state.anchorWall = wall
            state.speed = max(speed, 0)
        }
    }

    private static func time(in state: State, wall: Date) -> Date {
        state.anchorTime.addingTimeInterval(wall.timeIntervalSince(state.anchorWall) * state.speed)
    }
}
