import Foundation

public enum LockError: Error, Sendable, Hashable {
    case playerLocked(UUID)
}

/// The tournament's games, used to decide which players are locked (RULES.md §6).
public struct TournamentSchedule: Sendable {
    public var games: [Game]

    public init(games: [Game]) {
        self.games = games
    }

    /// "Midnight after the last game" is midnight Eastern for every league (RULES.md §6).
    public static let timeZone: TimeZone = {
        guard let eastern = TimeZone(identifier: "America/New_York") else {
            preconditionFailure("America/New_York time zone is unavailable; install tzdata on the server.")
        }
        return eastern
    }()

    /// When players who played in `round` unlock, or `nil` while the round is
    /// still going.
    public func unlockTime(for round: TournamentRound, settings: LeagueSettings) -> Date? {
        let roundGames = games.filter { $0.round == round }
        guard !roundGames.isEmpty, roundGames.allSatisfy({ $0.status == .final }) else { return nil }
        guard let lastEnd = roundGames.compactMap(\.endedAt).max() else { return nil }
        guard settings.delaysUnlockUntilMidnight else { return lastEnd }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.timeZone
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: lastEnd))
    }

    /// Whether players from `ncaaTeamID` are locked at `now`: their game in a
    /// scoring round has tipped off, and that round hasn't unlocked yet.
    /// Rounds that don't count for scoring never lock (RULES.md §9).
    public func isLocked(ncaaTeamID: UUID, at now: Date, settings: LeagueSettings) -> Bool {
        games.contains { game in
            guard game.involves(ncaaTeamID),
                  settings.countsForScoring(game.round),
                  game.tipOff <= now
            else { return false }

            guard let unlock = unlockTime(for: game.round, settings: settings) else { return true }
            return now < unlock
        }
    }

    public func isLocked(_ player: Player, at now: Date, settings: LeagueSettings) -> Bool {
        isLocked(ncaaTeamID: player.ncaaTeamID, at: now, settings: settings)
    }

    /// Every locked player touched by changing a roster from `old` to `new`:
    /// added, dropped, or moved between slots.
    ///
    /// This includes eliminated players: a locked player can't be dropped to
    /// open a roster spot mid-round (RULES.md §6, §8).
    public func lockViolations(
        from old: Roster,
        to new: Roster,
        pool: PlayerPool,
        at now: Date,
        settings: LeagueSettings
    ) -> [LockError] {
        let oldSlots = Dictionary(old.entries.map { ($0.playerID, $0.slot) }, uniquingKeysWith: { first, _ in first })
        let newSlots = Dictionary(new.entries.map { ($0.playerID, $0.slot) }, uniquingKeysWith: { first, _ in first })

        // Sorted so the result is the same every time.
        let touched = Set(oldSlots.keys).union(newSlots.keys).sorted { $0.uuidString < $1.uuidString }
        var errors: [LockError] = []
        for playerID in touched {
            let oldSlot = oldSlots[playerID]
            let newSlot = newSlots[playerID]
            guard oldSlot != newSlot, let player = pool.players[playerID] else { continue }
            if isLocked(player, at: now, settings: settings) {
                errors.append(.playerLocked(playerID))
            }
        }
        return errors
    }
}

extension Game {
    /// Where each rostered player from this game's two schools sits at tip-off.
    /// The server records these when the game starts (RULES.md §5.4).
    public func lineupSnapshots(rosters: [Roster], pool: PlayerPool) -> [LineupSnapshot] {
        rosters.flatMap { roster in
            roster.entries.compactMap { entry -> LineupSnapshot? in
                guard let player = pool.players[entry.playerID], involves(player.ncaaTeamID) else { return nil }
                return LineupSnapshot(fantasyTeamID: roster.teamID, playerID: entry.playerID, gameID: id, isStarter: entry.slot.isStarter)
            }
        }
    }
}
