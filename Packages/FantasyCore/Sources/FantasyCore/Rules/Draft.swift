import Foundation

/// One pick in the draft order.
public struct DraftSlot: Codable, Sendable, Hashable {
    /// 1-based.
    public var round: Int
    /// 1-based position within the round.
    public var pickInRound: Int
    /// 1-based position in the whole draft.
    public var overall: Int
    public var teamID: UUID

    public init(round: Int, pickInRound: Int, overall: Int, teamID: UUID) {
        self.round = round
        self.pickInRound = pickInRound
        self.overall = overall
        self.teamID = teamID
    }
}

public struct DraftPick: Codable, Sendable, Hashable {
    public var slot: DraftSlot
    public var playerID: UUID
    /// True when the timer ran out, the commissioner forced it, or the team is CPU.
    public var isAutoPick: Bool

    public init(slot: DraftSlot, playerID: UUID, isAutoPick: Bool) {
        self.slot = slot
        self.playerID = playerID
        self.isAutoPick = isAutoPick
    }
}

public enum DraftError: Error, Sendable, Hashable {
    case draftComplete
    case notOnTheClock(UUID)
    case unknownPlayer(UUID)
    case playerAlreadyDrafted(UUID)
    case playerEliminated(UUID)
    case noRosterSpot(UUID)
    /// No available player fits the team's roster.
    case noEligiblePlayer
}

/// A snake draft in progress (RULES.md §4). Each team drafts a full roster.
public struct Draft: Codable, Sendable, Hashable {
    public let settings: LeagueSettings
    public let order: [DraftSlot]
    public private(set) var picks: [DraftPick] = []
    /// Picks skipped because no available player fit the team (RULES.md §4).
    public private(set) var skippedSlots: [DraftSlot] = []
    public private(set) var rosters: [UUID: Roster]

    /// Teams must already have draft positions (see `randomDraftPositions`).
    public init(teams: [FantasyTeam], settings: LeagueSettings) {
        self.settings = settings
        self.order = Self.snakeOrder(teams: teams, rounds: settings.rosterSize)
        self.rosters = Dictionary(teams.map { ($0.id, Roster(teamID: $0.id)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Odd rounds go in draft position order; even rounds go in reverse.
    public static func snakeOrder(teams: [FantasyTeam], rounds: Int) -> [DraftSlot] {
        let sorted = teams.sorted { $0.draftPosition < $1.draftPosition }
        guard rounds > 0, !sorted.isEmpty else { return [] }

        var order: [DraftSlot] = []
        for round in 1...rounds {
            let roundTeams = round.isMultiple(of: 2) ? sorted.reversed() : sorted
            for (index, team) in roundTeams.enumerated() {
                order.append(DraftSlot(round: round, pickInRound: index + 1, overall: order.count + 1, teamID: team.id))
            }
        }
        return order
    }

    /// Returns the teams with draft positions 1...n in random order (RULES.md §4).
    public static func randomDraftPositions<G: RandomNumberGenerator>(
        for teams: [FantasyTeam],
        using generator: inout G
    ) -> [FantasyTeam] {
        teams.shuffled(using: &generator).enumerated().map { index, team in
            var team = team
            team.draftPosition = index + 1
            return team
        }
    }

    /// The pick that's on the clock, or `nil` when the draft is over.
    public var currentSlot: DraftSlot? {
        let made = picks.count + skippedSlots.count
        return made < order.count ? order[made] : nil
    }

    /// Skips the current pick. Only for when `autoPick` throws `.noEligiblePlayer`.
    public mutating func skipCurrentPick() {
        guard let slot = currentSlot else { return }
        skippedSlots.append(slot)
    }

    public var isComplete: Bool { currentSlot == nil }

    public var draftedPlayerIDs: Set<UUID> { Set(picks.map(\.playerID)) }

    /// Makes the current pick for `teamID` and places the player on their roster.
    public mutating func pick(
        _ playerID: UUID,
        by teamID: UUID,
        in pool: PlayerPool,
        isAutoPick: Bool = false
    ) throws(DraftError) {
        guard let slot = currentSlot else { throw .draftComplete }
        guard slot.teamID == teamID else { throw .notOnTheClock(teamID) }
        guard let player = pool.players[playerID] else { throw .unknownPlayer(playerID) }
        guard !draftedPlayerIDs.contains(playerID) else { throw .playerAlreadyDrafted(playerID) }
        guard !pool.isEliminated(player) else { throw .playerEliminated(playerID) }

        var roster = rosters[teamID] ?? Roster(teamID: teamID)
        guard let rosterSlot = settings.placement(for: player, in: roster) else { throw .noRosterSpot(playerID) }

        roster.entries.append(RosterEntry(playerID: playerID, slot: rosterSlot))
        rosters[teamID] = roster
        picks.append(DraftPick(slot: slot, playerID: playerID, isAutoPick: isAutoPick))
    }

    /// One saved step of a draft, in order.
    public enum Event: Codable, Sendable, Hashable {
        case pick(playerID: UUID, isAutoPick: Bool)
        case skip
    }

    /// Rebuilds a draft from saved events, e.g. after loading from a database.
    ///
    /// Events are trusted: they were validated when made. They aren't checked
    /// again, because things change after a pick. A player drafted before his
    /// First Four game may be eliminated by now (RULES.md §4). Players missing
    /// from `pool` go on the bench; events past the end of the draft are ignored.
    public init(teams: [FantasyTeam], settings: LeagueSettings, replaying events: [Event], pool: PlayerPool) {
        self.init(teams: teams, settings: settings)
        for event in events {
            guard let slot = currentSlot else { return }
            switch event {
            case .skip:
                skippedSlots.append(slot)
            case .pick(let playerID, let isAutoPick):
                var roster = rosters[slot.teamID] ?? Roster(teamID: slot.teamID)
                let rosterSlot = pool.players[playerID].flatMap { settings.placement(for: $0, in: roster) } ?? .bench
                roster.entries.append(RosterEntry(playerID: playerID, slot: rosterSlot))
                rosters[slot.teamID] = roster
                picks.append(DraftPick(slot: slot, playerID: playerID, isAutoPick: isAutoPick))
            }
        }
    }

    /// The player an auto-pick would choose for the team on the clock.
    /// `schedule` decides each team's expected games left (RULES.md §5.3).
    public func autoPickChoice(in pool: PlayerPool, schedule: TournamentSchedule) -> Player? {
        guard let slot = currentSlot else { return nil }
        let drafted = draftedPlayerIDs
        let available = pool.players.values.filter { !drafted.contains($0.id) }
        let roster = rosters[slot.teamID] ?? Roster(teamID: slot.teamID)
        return settings.bestAvailable(Array(available), for: roster, in: pool, schedule: schedule)
    }

    /// Picks the best available player for the team on the clock: used when the
    /// timer runs out, the commissioner forces a pick, or the team is CPU.
    @discardableResult
    public mutating func autoPick(in pool: PlayerPool, schedule: TournamentSchedule) throws(DraftError) -> DraftPick {
        guard let slot = currentSlot else { throw .draftComplete }
        guard let player = autoPickChoice(in: pool, schedule: schedule) else { throw .noEligiblePlayer }
        try pick(player.id, by: slot.teamID, in: pool, isAutoPick: true)
        return picks[picks.count - 1]
    }
}
