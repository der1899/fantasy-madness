import FantasyCore
import Foundation
import Observation

/// Testing controls for a server in simulation mode
/// (docs/System_Architecture.md §4.1): load a mock tournament, move tournament
/// time forward, and set how fast the clock runs on its own.
@Observable
final class SimulationModel {
    /// How fast the simulated clock runs on its own.
    struct Speed: Hashable, Identifiable {
        let value: Double
        let label: String
        var id: Double { value }

        static let choices = [
            Speed(value: 0, label: "Paused"),
            Speed(value: 1, label: "Real time"),
            Speed(value: 60, label: "1 min = 1 hour"),
            Speed(value: 360, label: "1 min = 6 hours"),
            Speed(value: 1440, label: "1 min = 1 day"),
        ]
    }

    private(set) var tournament: TournamentResponse?
    private(set) var status: SimulationStatusResponse?
    private(set) var hasLoaded = false
    private(set) var problem: String?
    /// The leagues-in-progress conflict, waiting for the user to confirm a
    /// forced restart.
    private(set) var needsForceConfirmation = false
    private(set) var isWorking = false

    private let session: Session
    private let leagues: LeagueStore

    init(session: Session, leagues: LeagueStore) {
        self.session = session
        self.leagues = leagues
    }

    // MARK: - Loading

    func load() async {
        do {
            tournament = try await session.send(.tournament)
            status = try await session.send(.simulationStatus)
            problem = nil
        } catch {
            if error.code == APIErrorCode.noTournament {
                tournament = nil
                status = nil
            } else {
                problem = Self.describe(error)
            }
        }
        hasLoaded = true
    }

    // MARK: - Controls

    func start(seed: UInt64?, force: Bool) async {
        await perform { () async throws(APIClientError) in
            tournament = try await session.send(.startSimulation(StartSimulationRequest(seed: seed, force: force ? true : nil)))
            status = try await session.send(.simulationStatus)
            needsForceConfirmation = false
        }
    }

    func cancelForce() {
        needsForceConfirmation = false
        problem = nil
    }

    func advance(_ mode: AdvanceSimulationRequest.Mode, hours: Double? = nil) async {
        await perform { () async throws(APIClientError) in
            status = try await session.send(.advanceSimulation(AdvanceSimulationRequest(mode: mode, hours: hours)))
            tournament = try await session.send(.tournament)
        }
    }

    func setSpeed(_ speed: Double) async {
        await perform { () async throws(APIClientError) in
            status = try await session.send(.setSimulationSpeed(speed))
        }
    }

    private func perform(_ action: () async throws(APIClientError) -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await action()
            problem = nil
        } catch {
            problem = Self.describe(error)
            if error.code == APIErrorCode.leaguesInProgress { needsForceConfirmation = true }
        }
        // League statuses change as the tournament moves (complete) or restarts (setup).
        await leagues.load()
    }

    private static func describe(_ error: APIClientError) -> String {
        // The admin routes don't exist unless the server is in simulation mode.
        if case .server(404, let body) = error, body.code == nil {
            return "This server isn't in simulation mode. Start it with SIMULATION_MODE=true."
        }
        return error.message
    }
}
