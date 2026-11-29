import Foundation

/// Request and response bodies for `/tournament`, `/admin/sim`, and league
/// player lists. Shared by the server and the app.

public struct StartSimulationRequest: Codable, Sendable, Hashable {
    /// The same seed always produces the same tournament. When omitted, the
    /// server picks a random one from 1 to 999,999.
    public var seed: UInt64?
    /// Required to restart while a league is drafting or later. Those leagues
    /// go back to setup.
    public var force: Bool?

    public init(seed: UInt64? = nil, force: Bool? = nil) {
        self.seed = seed
        self.force = force
    }
}

public struct TournamentResponse: Codable, Sendable, Hashable {
    /// Set for simulated tournaments.
    public var seed: UInt64?
    /// The earliest round with a game that isn't final; `nil` once it's over.
    public var currentRound: TournamentRound?
    public var isComplete: Bool
    /// The draft must finish before the first scoring game (RULES.md §4).
    public var firstTipOff: Date?
    public var teamCount: Int
    public var playerCount: Int

    public init(seed: UInt64?, currentRound: TournamentRound?, isComplete: Bool, firstTipOff: Date?, teamCount: Int, playerCount: Int) {
        self.seed = seed
        self.currentRound = currentRound
        self.isComplete = isComplete
        self.firstTipOff = firstTipOff
        self.teamCount = teamCount
        self.playerCount = playerCount
    }
}

public struct SchoolResponse: Codable, Sendable, Hashable {
    public var id: UUID
    public var name: String
    public var seed: Int
    public var region: String
    public var isEliminated: Bool

    public init(id: UUID, name: String, seed: Int, region: String, isEliminated: Bool) {
        self.id = id
        self.name = name
        self.seed = seed
        self.region = region
        self.isEliminated = isEliminated
    }
}

public struct BracketTeam: Codable, Sendable, Hashable {
    public var school: SchoolResponse
    /// Real basketball points: the team's box scores added up. `nil` before tip-off.
    public var score: Int?

    public init(school: SchoolResponse, score: Int?) {
        self.school = school
        self.score = score
    }
}

public struct BracketGame: Codable, Sendable, Hashable {
    public var id: UUID
    public var round: TournamentRound
    public var tipOff: Date
    public var status: GameStatus
    public var teams: [BracketTeam]
    public var winnerID: UUID?

    public init(id: UUID, round: TournamentRound, tipOff: Date, status: GameStatus, teams: [BracketTeam], winnerID: UUID?) {
        self.id = id
        self.round = round
        self.tipOff = tipOff
        self.status = status
        self.teams = teams
        self.winnerID = winnerID
    }
}

/// Games that exist so far, grouped by round in tournament order. Later-round
/// games appear once both teams are known.
public struct BracketResponse: Codable, Sendable, Hashable {
    public struct Round: Codable, Sendable, Hashable {
        public var round: TournamentRound
        public var games: [BracketGame]

        public init(round: TournamentRound, games: [BracketGame]) {
            self.round = round
            self.games = games
        }
    }

    public var rounds: [Round]

    public init(rounds: [Round]) {
        self.rounds = rounds
    }
}

/// A player with projections under one league's settings (RULES.md §5.3).
public struct PlayerSummary: Codable, Sendable, Hashable {
    public var id: UUID
    public var name: String
    public var position: Position
    public var school: SchoolResponse
    public var seasonAverages: SeasonAverages
    public var projectedPointsPerGame: Decimal
    public var projectedTournamentPoints: Decimal
    /// The fantasy team in this league that has him, if any.
    public var fantasyTeamID: UUID?
    /// Unowned but in a drop wait: add him by waiver claim (RULES.md §7).
    public var isClaimOnly: Bool

    public init(
        id: UUID,
        name: String,
        position: Position,
        school: SchoolResponse,
        seasonAverages: SeasonAverages,
        projectedPointsPerGame: Decimal,
        projectedTournamentPoints: Decimal,
        fantasyTeamID: UUID? = nil,
        isClaimOnly: Bool = false
    ) {
        self.id = id
        self.name = name
        self.position = position
        self.school = school
        self.seasonAverages = seasonAverages
        self.projectedPointsPerGame = projectedPointsPerGame
        self.projectedTournamentPoints = projectedTournamentPoints
        self.fantasyTeamID = fantasyTeamID
        self.isClaimOnly = isClaimOnly
    }
}

/// `GET /leagues/:leagueID/players`, best projected tournament points first.
public struct PlayerListResponse: Codable, Sendable, Hashable {
    /// Players matching the filters, before `limit` and `offset`.
    public var total: Int
    public var players: [PlayerSummary]
    /// With a `fitsTeam` filter: the positions that team can still fill once
    /// its bench is full (`LeagueSettings.openPositions(in:)`). `nil` when any
    /// position fits, or without the filter.
    public var openPositions: [Position]?

    public init(total: Int, players: [PlayerSummary], openPositions: [Position]? = nil) {
        self.total = total
        self.players = players
        self.openPositions = openPositions
    }

    public static let defaultLimit = 50
    public static let maximumLimit = 200
}

public struct GameLogEntry: Codable, Sendable, Hashable {
    public var gameID: UUID
    public var round: TournamentRound
    public var tipOff: Date
    public var status: GameStatus
    public var opponent: SchoolResponse
    /// `nil` before the game has a box score.
    public var stats: StatLine?
    /// Under the league's settings. `nil` with no box score, or when the game
    /// doesn't count (First Four with First Four scoring off).
    public var fantasyPoints: Decimal?

    public init(
        gameID: UUID,
        round: TournamentRound,
        tipOff: Date,
        status: GameStatus,
        opponent: SchoolResponse,
        stats: StatLine?,
        fantasyPoints: Decimal?
    ) {
        self.gameID = gameID
        self.round = round
        self.tipOff = tipOff
        self.status = status
        self.opponent = opponent
        self.stats = stats
        self.fantasyPoints = fantasyPoints
    }
}

/// `GET /leagues/:leagueID/players/:playerID`.
public struct PlayerDetailResponse: Codable, Sendable, Hashable {
    public var player: PlayerSummary
    /// The player's tournament games so far, in order.
    public var gameLog: [GameLogEntry]
    /// What he has scored for each fantasy team in this league, most first,
    /// including teams that have since dropped him.
    public var pointsByTeam: [PlayerTeamPoints]

    public init(player: PlayerSummary, gameLog: [GameLogEntry], pointsByTeam: [PlayerTeamPoints] = []) {
        self.player = player
        self.gameLog = gameLog
        self.pointsByTeam = pointsByTeam
    }
}

/// `GET /admin/sim` and the response to every simulation control.
public struct SimulationStatusResponse: Codable, Sendable, Hashable {
    public var seed: UInt64?
    /// The simulated clock's current time.
    public var simulatedTime: Date
    /// 0 is paused; 60 means one real minute is one tournament hour.
    public var speed: Double
    public var eventsPlayed: Int
    public var currentRound: TournamentRound?
    /// When the next tip-off or final happens; `nil` once the tournament is over.
    public var nextEventAt: Date?
    public var isComplete: Bool

    public init(
        seed: UInt64?, simulatedTime: Date, speed: Double, eventsPlayed: Int,
        currentRound: TournamentRound?, nextEventAt: Date?, isComplete: Bool
    ) {
        self.seed = seed
        self.simulatedTime = simulatedTime
        self.speed = speed
        self.eventsPlayed = eventsPlayed
        self.currentRound = currentRound
        self.nextEventAt = nextEventAt
        self.isComplete = isComplete
    }
}

/// `POST /admin/sim/advance`. Jumps tournament time forward; everything in
/// between (games, snapshots, unlock processing) happens in order.
public struct AdvanceSimulationRequest: Codable, Sendable, Hashable {
    public enum Mode: String, Codable, Sendable, CaseIterable {
        /// Up to and including the next tip-off or final.
        case nextEvent
        /// Until the current round has finished and unlocked in every league.
        case endOfRound
        /// Forward by `hours`.
        case hours
        /// Through the championship.
        case endOfTournament
    }

    public var mode: Mode
    /// Used with `.hours`.
    public var hours: Double?

    public init(mode: Mode, hours: Double? = nil) {
        self.mode = mode
        self.hours = hours
    }
}

/// `POST /admin/sim/speed`.
public struct SetSimulationSpeedRequest: Codable, Sendable, Hashable {
    public var speed: Double

    public init(speed: Double) {
        self.speed = speed
    }
}

/// `POST /admin/sim/stat-correction`: replace a box score (RULES.md §5.4).
public struct StatCorrectionRequest: Codable, Sendable, Hashable {
    public var playerID: UUID
    public var gameID: UUID
    public var stats: StatLine

    public init(playerID: UUID, gameID: UUID, stats: StatLine) {
        self.playerID = playerID
        self.gameID = gameID
        self.stats = stats
    }
}

extension APIErrorCode {
    public static let noTournament = "no_tournament"
    public static let leaguesInProgress = "leagues_in_progress"
}

/// One player's line in a game's box score, under one league's scoring.
public struct GamePlayerLine: Codable, Sendable, Hashable {
    public var player: PlayerReference
    public var position: Position
    /// `nil` until he has a box score for this game.
    public var stats: StatLine?
    /// His fantasy points for this game under the league's settings; `nil`
    /// without stats or when the round doesn't count (RULES.md §9).
    public var fantasyPoints: Decimal?
    /// The fantasy team he counts for in this game: once it has started, the
    /// team whose lineup had him at tip-off (RULES.md §5.4); before that, the
    /// team that has him now. `nil` for nobody.
    public var fantasyTeamID: UUID?
    /// Whether he started for `fantasyTeamID`, at the same moment.
    public var isStarter: Bool?

    public init(player: PlayerReference, position: Position, stats: StatLine?, fantasyPoints: Decimal?,
                fantasyTeamID: UUID?, isStarter: Bool?) {
        self.player = player
        self.position = position
        self.stats = stats
        self.fantasyPoints = fantasyPoints
        self.fantasyTeamID = fantasyTeamID
        self.isStarter = isStarter
    }
}

/// One school's side of a game.
public struct GameBoxScoreTeam: Codable, Sendable, Hashable {
    public var school: SchoolResponse
    /// Best fantasy points first, then by name.
    public var players: [GamePlayerLine]

    public init(school: SchoolResponse, players: [GamePlayerLine]) {
        self.school = school
        self.players = players
    }
}

/// `GET /leagues/:leagueID/games/:gameID`: a bracket game with both
/// schools' box scores under the league's scoring. Members only.
public struct GameDetailResponse: Codable, Sendable, Hashable {
    public var game: BracketGame
    /// In the same order as `game.teams`.
    public var teams: [GameBoxScoreTeam]

    public init(game: BracketGame, teams: [GameBoxScoreTeam]) {
        self.game = game
        self.teams = teams
    }
}
