import FantasyCore
import Fluent
import Vapor

/// The loaded tournament, read from the database as FantasyCore types so the
/// rules code can work with it directly.
struct TournamentData: Sendable {
    var seed: UInt64?
    var teams: [NCAATeam]
    var players: [Player]
    var games: [Game]
    var stats: [PlayerGameStats]

    var pool: PlayerPool { PlayerPool(players: players, ncaaTeams: teams) }
    var schedule: TournamentSchedule { TournamentSchedule(games: games) }

    /// The earliest round with a game that isn't final. `nil` once every game
    /// is final.
    var currentRound: TournamentRound? {
        games.filter { $0.status != .final }.map(\.round).min()
    }

    var isComplete: Bool {
        games.contains { $0.round == .championship && $0.status == .final }
    }

    /// The tournament, or a 404 with `no_tournament` if none is loaded.
    static func load(on db: any Database) async throws -> TournamentData {
        guard let state = try await TournamentStateRecord.query(on: db).first() else {
            throw APIError(
                status: .notFound,
                reason: "No tournament has been loaded yet.",
                code: APIErrorCode.noTournament
            )
        }
        return TournamentData(
            seed: state.seed.flatMap(UInt64.init),
            teams: try await NCAATeamRecord.query(on: db).all().map { try $0.model() },
            players: try await PlayerRecord.query(on: db).all().map { try $0.model() },
            games: try await GameRecord.query(on: db).all().map { try $0.model() },
            stats: try await PlayerGameStatsRecord.query(on: db).all().map { $0.model() }
        )
    }

    func response() -> TournamentResponse {
        TournamentResponse(
            seed: seed,
            currentRound: currentRound,
            isComplete: isComplete,
            firstTipOff: games.map(\.tipOff).min(),
            teamCount: teams.count,
            playerCount: players.count
        )
    }
}

extension NCAATeam {
    var response: SchoolResponse {
        SchoolResponse(id: id, name: name, seed: seed, region: region, isEliminated: isEliminated)
    }
}
