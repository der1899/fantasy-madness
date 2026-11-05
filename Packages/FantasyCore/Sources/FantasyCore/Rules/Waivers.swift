import Foundation

/// A request to add a free agent, optionally dropping a player (RULES.md §7).
public struct WaiverClaim: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public var teamID: UUID
    public var addPlayerID: UUID
    public var dropPlayerID: UUID?
    public var submittedAt: Date
    /// The team's own ranking for this claim; 1 is tried first. Ranked claims
    /// go before unranked ones, and unranked claims go oldest first.
    public var rank: Int?

    public init(
        id: UUID = UUID(),
        teamID: UUID,
        addPlayerID: UUID,
        dropPlayerID: UUID? = nil,
        submittedAt: Date,
        rank: Int? = nil
    ) {
        self.id = id
        self.teamID = teamID
        self.addPlayerID = addPlayerID
        self.dropPlayerID = dropPlayerID
        self.submittedAt = submittedAt
        self.rank = rank
    }

    /// The order a team's own claims are tried in.
    static func teamOrder(_ lhs: WaiverClaim, _ rhs: WaiverClaim) -> Bool {
        let left = (lhs.rank ?? .max, lhs.submittedAt, lhs.id.uuidString)
        let right = (rhs.rank ?? .max, rhs.submittedAt, rhs.id.uuidString)
        return left < right
    }
}

public enum WaiverFailure: Error, Sendable, Hashable {
    case unknownTeam
    case unknownPlayer
    case playerAlreadyOwned
    case playerEliminated
    case dropPlayerNotOnRoster
    case noRosterSpot
}

public enum WaiverOutcome: Sendable, Hashable {
    case awarded
    case failed(WaiverFailure)
}

public struct WaiverResult: Sendable {
    public var rosters: [UUID: Roster]
    /// Keyed by claim ID.
    public var outcomes: [UUID: WaiverOutcome]
}

public enum Waivers {
    /// Waiver priority, first to last (RULES.md §7). Reverse of the standings:
    /// fewest starter points first, then fewest bench points, then reverse
    /// draft order. The first run uses reverse draft order only.
    public static func order(teams: [FantasyTeam], scores: [UUID: TeamScore], isFirstRun: Bool) -> [UUID] {
        teams.sorted { lhs, rhs in
            if !isFirstRun {
                let left = scores[lhs.id] ?? .zero
                let right = scores[rhs.id] ?? .zero
                if left.starterPoints != right.starterPoints {
                    return left.starterPoints < right.starterPoints
                }
                if left.benchPoints != right.benchPoints {
                    return left.benchPoints < right.benchPoints
                }
            }
            return lhs.draftPosition > rhs.draftPosition
        }
        .map(\.id)
    }

    /// Runs the claims batch (RULES.md §7).
    ///
    /// Teams take turns in waiver order. On each turn a team gets at most one
    /// player: its first claim (by rank, then oldest) that can still succeed.
    /// Claims that fail are skipped. Turns repeat until every claim has been tried.
    public static func process(
        claims: [WaiverClaim],
        order: [UUID],
        rosters: [UUID: Roster],
        pool: PlayerPool,
        settings: LeagueSettings
    ) -> WaiverResult {
        var rosters = rosters
        var outcomes: [UUID: WaiverOutcome] = [:]
        var queues = Dictionary(grouping: claims, by: \.teamID).mapValues { $0.sorted(by: WaiverClaim.teamOrder) }

        // Claims from teams not in the order can never be processed.
        for (teamID, teamClaims) in queues where !order.contains(teamID) {
            for claim in teamClaims { outcomes[claim.id] = .failed(.unknownTeam) }
            queues[teamID] = nil
        }

        while queues.values.contains(where: { !$0.isEmpty }) {
            for teamID in order {
                turn: while var queue = queues[teamID], !queue.isEmpty {
                    let claim = queue.removeFirst()
                    queues[teamID] = queue
                    do throws(WaiverFailure) {
                        try add(claim.addPlayerID, dropping: claim.dropPlayerID, to: teamID, rosters: &rosters, pool: pool, settings: settings)
                        outcomes[claim.id] = .awarded
                        break turn
                    } catch {
                        outcomes[claim.id] = .failed(error)
                    }
                }
            }
        }
        return WaiverResult(rosters: rosters, outcomes: outcomes)
    }

    /// Adds an unowned player to a team, optionally dropping one first. Used by
    /// the claims batch and first-come-first-served pickups. Callers must check
    /// player locks separately for pickups (RULES.md §6).
    public static func add(
        _ playerID: UUID,
        dropping dropPlayerID: UUID?,
        to teamID: UUID,
        rosters: inout [UUID: Roster],
        pool: PlayerPool,
        settings: LeagueSettings
    ) throws(WaiverFailure) {
        guard var roster = rosters[teamID] else { throw .unknownTeam }
        guard let player = pool.players[playerID] else { throw .unknownPlayer }
        // RULES.md §2: a player can be on only one fantasy team per league.
        guard !rosters.values.contains(where: { $0.entries.contains { $0.playerID == playerID } }) else {
            throw .playerAlreadyOwned
        }
        guard !pool.isEliminated(player) else { throw .playerEliminated }

        if let dropPlayerID {
            guard let index = roster.entries.firstIndex(where: { $0.playerID == dropPlayerID }) else {
                throw .dropPlayerNotOnRoster
            }
            roster.entries.remove(at: index)
        }
        guard let slot = settings.placement(for: player, in: roster) else { throw .noRosterSpot }

        roster.entries.append(RosterEntry(playerID: playerID, slot: slot))
        rosters[teamID] = roster
    }
}
