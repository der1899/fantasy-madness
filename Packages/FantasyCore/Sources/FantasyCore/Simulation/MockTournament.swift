import Foundation

/// Something that happened in a simulated tournament.
public enum SimulationEvent: Sendable, Hashable {
    case tipOff(Game)
    case final(Game)

    public var game: Game {
        switch self {
        case .tipOff(let game), .final(let game): game
        }
    }
}

/// A fake NCAA tournament for testing without a real data source.
///
/// Builds a 68-team field (4 regions × 16 seeds, plus 4 First Four teams) with
/// 13 players per team and their season averages. Games are played one event at
/// a time: a tip-off, then a final with box scores. Winners move through the
/// bracket, and later-round games are created once both teams are known.
///
/// The same seed always produces the same tournament.
public struct MockTournament: Sendable {
    public static let regions = ["East", "West", "South", "Midwest"]
    public static let playersPerTeam = 13
    /// How long every game lasts.
    public static let gameLength: TimeInterval = 2 * 60 * 60

    /// The mock schedule is laid out in Eastern time, like the real tournament.
    public static let timeZone: TimeZone = {
        guard let eastern = TimeZone(identifier: "America/New_York") else {
            preconditionFailure("America/New_York time zone is unavailable; install tzdata.")
        }
        return eastern
    }()

    public private(set) var ncaaTeams: [NCAATeam] = []
    public private(set) var players: [Player] = []
    public private(set) var games: [Game] = []
    public private(set) var stats: [PlayerGameStats] = []

    private let year: Int
    private var generator: SeededGenerator
    /// Separate from `generator`, so names never change the teams, stats, or
    /// results a seed produces.
    private var nameGenerator: SeededGenerator
    private var usedNames: Set<String> = []
    /// Hidden team quality. Higher usually wins.
    private var strength: [UUID: Double] = [:]
    /// Season averages in tenths, in `StatLine` field order, for generating box scores.
    private var averageTenths: [UUID: [Int]] = [:]
    /// The two teams for each bracket game; a game is created when both are known.
    private var slots: [BracketSlot: [UUID?]] = [:]
    private var slotForGame: [UUID: BracketSlot] = [:]

    private struct BracketSlot: Hashable, Sendable {
        let round: TournamentRound
        /// Position within the round, in bracket order (East first).
        let index: Int
    }

    /// Seed pairings for each region's Round of 64, in bracket order. Neighbors
    /// meet in the Round of 32 (1/16 plays 8/9, and so on).
    private static let roundOf64Pairings = [(1, 16), (8, 9), (5, 12), (4, 13), (6, 11), (3, 14), (7, 10), (2, 15)]

    public init(seed: UInt64, year: Int = 2027) {
        self.year = year
        self.generator = SeededGenerator(seed: seed)
        self.nameGenerator = SeededGenerator(seed: seed ^ 0x4E41_4D45_5321)
        buildField()
    }

    // MARK: - Reading state

    public var pool: PlayerPool {
        PlayerPool(players: players, ncaaTeams: ncaaTeams)
    }

    public var schedule: TournamentSchedule {
        TournamentSchedule(games: games)
    }

    public var isComplete: Bool {
        games.contains { $0.round == .championship && $0.status == .final }
    }

    /// The first tip-off. The draft must finish before this.
    public var firstTipOff: Date? {
        games.map(\.tipOff).min()
    }

    /// When the next event happens, or `nil` when the tournament is over.
    public var nextEventDate: Date? {
        nextEvent()?.date
    }

    // MARK: - Advancing

    /// Plays the next tip-off or final.
    public mutating func advanceToNextEvent() -> SimulationEvent? {
        guard let (index, date) = nextEvent() else { return nil }

        if games[index].status == .scheduled {
            games[index].status = .inProgress
            return .tipOff(games[index])
        }
        finish(gameAt: index, endedAt: date)
        return .final(games[index])
    }

    /// Plays every event up to and including `date`.
    public mutating func advance(through date: Date) -> [SimulationEvent] {
        var events: [SimulationEvent] = []
        while let next = nextEventDate, next <= date, let event = advanceToNextEvent() {
            events.append(event)
        }
        return events
    }

    /// Replaces a player's box score, like a stat correction from a data
    /// provider (RULES.md §5.4). Returns false if there was no box score to replace.
    @discardableResult
    public mutating func correctStats(_ corrected: PlayerGameStats) -> Bool {
        guard let index = stats.firstIndex(where: { $0.playerID == corrected.playerID && $0.gameID == corrected.gameID }) else {
            return false
        }
        stats[index] = corrected
        return true
    }

    /// The earliest upcoming tip-off or final. Finals win ties, so a game ends
    /// before another starts at the same moment.
    private func nextEvent() -> (index: Int, date: Date)? {
        var best: (index: Int, date: Date, isFinal: Bool)?
        for (index, game) in games.enumerated() {
            let candidate: (Date, Bool)
            switch game.status {
            case .scheduled: candidate = (game.tipOff, false)
            case .inProgress: candidate = (game.tipOff.addingTimeInterval(Self.gameLength), true)
            case .final: continue
            }
            if let current = best {
                let earlier = candidate.0 < current.date
                let sameTimeButFinal = candidate.0 == current.date && candidate.1 && !current.isFinal
                guard earlier || sameTimeButFinal else { continue }
            }
            best = (index, candidate.0, candidate.1)
        }
        return best.map { ($0.index, $0.date) }
    }

    // MARK: - Field

    private mutating func buildField() {
        for (regionIndex, region) in Self.regions.enumerated() {
            // East and West have two 16 seeds; South and Midwest have two 11 seeds.
            let playInSeed = regionIndex < 2 ? 16 : 11
            var teamsBySeed: [Int: UUID] = [:]

            for seed in 1...16 {
                teamsBySeed[seed] = addTeam(name: nextSchoolName(), seed: seed, region: region)
            }
            let playIn = addTeam(name: nextSchoolName(), seed: playInSeed, region: region)

            // First Four: the two play-in teams meet; the winner fills the
            // lower-seed side of a Round of 64 game.
            if let original = teamsBySeed[playInSeed] {
                fill(BracketSlot(round: .firstFour, index: regionIndex), side: 0, with: original)
                fill(BracketSlot(round: .firstFour, index: regionIndex), side: 1, with: playIn)
            }
            for (pairingIndex, (high, low)) in Self.roundOf64Pairings.enumerated() {
                let slot = BracketSlot(round: .roundOf64, index: regionIndex * 8 + pairingIndex)
                if let team = teamsBySeed[high] { fill(slot, side: 0, with: team) }
                if low != playInSeed, let team = teamsBySeed[low] { fill(slot, side: 1, with: team) }
            }
        }
    }

    private mutating func addTeam(name: String, seed: Int, region: String) -> UUID {
        let team = NCAATeam(id: nextUUID(), name: name, seed: seed, region: region)
        ncaaTeams.append(team)
        // Better seeds are usually stronger, with some randomness.
        strength[team.id] = Double(17 - seed) + Double.random(in: 0...3, using: &generator)

        let positions: [Position] = [.pointGuard, .pointGuard, .shootingGuard, .shootingGuard, .shootingGuard,
                                     .smallForward, .smallForward, .smallForward, .powerForward, .powerForward,
                                     .powerForward, .center, .center]
        for (number, position) in positions.enumerated() {
            // The first player at each spot in the list gets bigger minutes.
            let isRegular = number % 2 == 0
            let tenths = [
                Int.random(in: isRegular ? 60...200 : 10...80, using: &generator),  // points
                Int.random(in: isRegular ? 20...90 : 5...40, using: &generator),    // rebounds
                Int.random(in: isRegular ? 5...60 : 0...20, using: &generator),     // assists
                Int.random(in: 0...20, using: &generator),                          // steals
                Int.random(in: 0...15, using: &generator),                          // blocks
                Int.random(in: 5...30, using: &generator),                          // turnovers
            ]
            let player = Player(
                id: nextUUID(),
                name: nextPlayerName(),
                ncaaTeamID: team.id,
                position: position,
                seasonAverages: SeasonAverages(
                    points: Decimal(tenths[0]) / 10,
                    rebounds: Decimal(tenths[1]) / 10,
                    assists: Decimal(tenths[2]) / 10,
                    steals: Decimal(tenths[3]) / 10,
                    blocks: Decimal(tenths[4]) / 10,
                    turnovers: Decimal(tenths[5]) / 10
                )
            )
            players.append(player)
            averageTenths[player.id] = tenths
        }
        return team.id
    }

    /// A made-up person's name, unique within the tournament.
    private mutating func nextPlayerName() -> String {
        while true {
            let first = Self.firstNames.randomElement(using: &nameGenerator) ?? "Alex"
            let last = Self.lastNames.randomElement(using: &nameGenerator) ?? "Smith"
            let name = "\(first) \(last)"
            if usedNames.insert(name).inserted { return name }
        }
    }

    /// A made-up school's name, unique within the tournament.
    private mutating func nextSchoolName() -> String {
        while true {
            let place = Self.schoolPlaces.randomElement(using: &nameGenerator) ?? "Cedar Ridge"
            let kind = Self.schoolKinds.randomElement(using: &nameGenerator) ?? "State"
            let name = kind.hasSuffix(" of") ? "\(kind) \(place)" : "\(place) \(kind)"
            if usedNames.insert(name).inserted { return name }
        }
    }

    // 40 × 6 = 240 combinations for 68 schools.
    private static let schoolPlaces = [
        "Ashford", "Bayview", "Blue Ridge", "Briarwood", "Cedar Ridge", "Clearwater", "Copper Valley", "Eastbrook",
        "Elm Grove", "Fairhaven", "Fox Hollow", "Glenmont", "Granite Falls", "Harbor City", "Highland Park", "Ironwood",
        "Juniper Hills", "Kingsport", "Lakeshore", "Lone Pine", "Maple Grove", "Meadowbrook", "Millbrook", "North Haven",
        "Oak Harbor", "Pine Valley", "Prairie View", "Redstone", "Riverbend", "Rockport", "Sandstone", "Silver Lake",
        "Stonebridge", "Summit City", "Sunset Bay", "Thornbury", "Timberline", "Westfield", "Willow Creek", "Wyndham",
    ]

    private static let schoolKinds = ["State", "Tech", "University", "College", "A&M", "University of"]

    // 60 × 60 = 3,600 combinations for 884 players.
    private static let firstNames = [
        "Aaron", "Adrian", "Andre", "Austin", "Brandon", "Bryce", "Caleb", "Cameron", "Carter", "Chris",
        "Cole", "Corey", "Darius", "David", "Derek", "Devin", "Dylan", "Elijah", "Eric", "Ethan",
        "Gavin", "Grant", "Isaiah", "Jackson", "Jalen", "Jamal", "Jason", "Jaylen", "Jordan", "Josh",
        "Julian", "Justin", "Kai", "Keegan", "Kevin", "Kyle", "Lamar", "Landon", "Logan", "Malik",
        "Marcus", "Mason", "Miles", "Nate", "Nick", "Noah", "Omar", "Owen", "Quinn", "Reggie",
        "Ryan", "Sam", "Terrence", "Tommy", "Trey", "Tyler", "Tyrese", "Victor", "Xavier", "Zach",
    ]

    private static let lastNames = [
        "Adams", "Allen", "Bailey", "Baker", "Bennett", "Brooks", "Brown", "Campbell", "Carter", "Coleman",
        "Collins", "Cooper", "Davis", "Diaz", "Edwards", "Ellis", "Evans", "Fisher", "Foster", "Garcia",
        "Graham", "Green", "Griffin", "Hall", "Harris", "Hayes", "Henderson", "Hill", "Howard", "Hughes",
        "Jackson", "James", "Jenkins", "Johnson", "Jordan", "Kelly", "King", "Lewis", "Martin", "Mitchell",
        "Moore", "Morgan", "Murphy", "Nelson", "Okafor", "Parker", "Perry", "Powell", "Reed", "Rivera",
        "Robinson", "Russell", "Sanders", "Scott", "Simmons", "Stewart", "Thomas", "Turner", "Walker", "Washington",
    ]

    /// A UUID from the seeded generator, so IDs repeat with the seed too.
    private mutating func nextUUID() -> UUID {
        let high = generator.next()
        let low = generator.next()
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            bytes[i] = UInt8(truncatingIfNeeded: high >> (8 * i))
            bytes[i + 8] = UInt8(truncatingIfNeeded: low >> (8 * i))
        }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    // MARK: - Bracket

    /// Puts a team into one side of a bracket game, creating the game once both
    /// sides are known.
    private mutating func fill(_ slot: BracketSlot, side: Int, with teamID: UUID) {
        var sides = slots[slot] ?? [nil, nil]
        sides[side] = teamID
        slots[slot] = sides

        guard let first = sides[0], let second = sides[1] else { return }
        let game = Game(id: nextUUID(), round: slot.round, firstTeamID: first, secondTeamID: second, tipOff: tipOff(for: slot))
        games.append(game)
        slotForGame[game.id] = slot
    }

    private mutating func finish(gameAt index: Int, endedAt: Date) {
        var game = games[index]
        let firstStrength = strength[game.firstTeamID] ?? 0
        let secondStrength = strength[game.secondTeamID] ?? 0
        // Logistic chance: a 1 seed beats a 16 seed about 95% of the time;
        // an 8 vs 9 game is close to a coin flip.
        let firstWinChance = 1 / (1 + exp(-(firstStrength - secondStrength) / 4))
        let firstWins = Double.random(in: 0..<1, using: &generator) < firstWinChance
        let winner = firstWins ? game.firstTeamID : game.secondTeamID
        let loser = firstWins ? game.secondTeamID : game.firstTeamID

        var gameStats: [PlayerGameStats] = []
        for player in players where game.involves(player.ncaaTeamID) {
            gameStats.append(PlayerGameStats(playerID: player.id, gameID: game.id, stats: boxScore(for: player.id)))
        }
        makeWinnerOutscoreLoser(&gameStats, winner: winner, loser: loser)
        stats += gameStats

        game.status = .final
        game.winnerID = winner
        game.endedAt = endedAt
        games[index] = game
        if let loserIndex = ncaaTeams.firstIndex(where: { $0.id == loser }) {
            ncaaTeams[loserIndex].isEliminated = true
        }
        advance(winner, from: game)
    }

    /// Box scores are drawn separately from the result, so the loser can end up
    /// with more points. When that happens, the winner's top scorer gets enough
    /// extra points to win by 1–7. No random numbers are used, so later games
    /// play out exactly as they would have (which keeps `SeedSurvival` accurate).
    private func makeWinnerOutscoreLoser(_ gameStats: inout [PlayerGameStats], winner: UUID, loser: UUID) {
        let schoolOf = Dictionary(players.map { ($0.id, $0.ncaaTeamID) }, uniquingKeysWith: { first, _ in first })
        func total(_ school: UUID) -> Int {
            gameStats.filter { schoolOf[$0.playerID] == school }.reduce(0) { $0 + $1.stats.points }
        }

        let deficit = total(loser) - total(winner)
        guard deficit >= 0,
              let topScorer = gameStats.indices
                .filter({ schoolOf[gameStats[$0].playerID] == winner })
                .max(by: { gameStats[$0].stats.points < gameStats[$1].stats.points })
        else { return }
        gameStats[topScorer].stats.points += deficit + 1 + deficit % 7
    }

    /// Sends a winner to their next bracket game.
    private mutating func advance(_ winner: UUID, from game: Game) {
        guard let slot = slotForGame[game.id] else { return }
        switch slot.round {
        case .firstFour:
            // First Four index = region. East/West play-ins feed the 1 vs 16
            // game; South/Midwest feed the 6 vs 11 game.
            let pairing = slot.index < 2 ? 0 : 4
            fill(BracketSlot(round: .roundOf64, index: slot.index * 8 + pairing), side: 1, with: winner)
        case .championship:
            return
        default:
            guard let nextRound = slot.round.next else { return }
            fill(BracketSlot(round: nextRound, index: slot.index / 2), side: slot.index % 2, with: winner)
        }
    }

    /// A box score around the player's season averages: each stat is the
    /// average times a random factor from 0.4 to 1.6.
    private mutating func boxScore(for playerID: UUID) -> StatLine {
        let tenths = averageTenths[playerID] ?? Array(repeating: 0, count: 6)
        let values = tenths.map { average in
            max(0, Int((Double(average) / 10 * Double.random(in: 0.4...1.6, using: &generator)).rounded()))
        }
        return StatLine(points: values[0], rebounds: values[1], assists: values[2],
                        steals: values[3], blocks: values[4], turnovers: values[5])
    }

    // MARK: - Schedule

    /// Tip-off times in Eastern time, modeled on a real tournament calendar.
    /// Every game ends before midnight.
    private func tipOff(for slot: BracketSlot) -> Date {
        let i = slot.index
        // (March day, hour, minute) — April dates use day 31 + n.
        let (day, hour, minute): (Int, Int, Int)
        switch slot.round {
        case .firstFour:    (day, hour, minute) = (16 + i / 2, 18 + (i % 2) * 2, 40)
        case .roundOf64:    (day, hour, minute) = (18 + i / 16, 12, (i % 16) * 35)
        case .roundOf32:    (day, hour, minute) = (20 + i / 8, 12, (i % 8) * 75)
        case .sweet16:      (day, hour, minute) = (25 + i / 4, 18, (i % 4) * 75)
        case .elite8:       (day, hour, minute) = (27 + i / 2, 16, (i % 2) * 150)
        case .finalFour:    (day, hour, minute) = (34, 18, i * 150)  // April 3
        case .championship: (day, hour, minute) = (36, 21, 0)        // April 5
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.timeZone
        let marchFirst = calendar.date(from: DateComponents(year: year, month: 3, day: 1)) ?? Date(timeIntervalSince1970: 0)
        let components = DateComponents(day: day - 1, hour: hour, minute: minute)
        return calendar.date(byAdding: components, to: marchFirst) ?? marchFirst
    }
}
