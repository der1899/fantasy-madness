import Foundation

public enum SimulationError: Error, Sendable, Hashable {
    case invalidSettings([LeagueSettingsError])
    case draft(DraftError)
    case invalidRoster(teamID: UUID, errors: [RosterError])
    case lockViolation(teamID: UUID, errors: [LockError])
    case playerOnMultipleTeams(UUID)
}

/// Everything that happened in a simulated league.
public struct SimulatedLeagueResult: Sendable {
    public var teams: [FantasyTeam]
    public var draft: Draft
    public var tournament: MockTournament
    public var rosters: [UUID: Roster]
    public var snapshots: [LineupSnapshot]
    public var standings: [Standing]
    /// More than one means the league ended in a tie (RULES.md §11).
    public var champions: [UUID]
    public var waiverRuns: Int
    public var awardedClaims: Int
}

/// Runs a whole league of CPU teams through a mock tournament in memory:
/// draft, tip-off snapshots, then drops, waivers, and lineups every time a
/// round unlocks.
///
/// Every roster change is checked against the roster and lock rules, and the
/// run stops with a `SimulationError` if one breaks them. This is the
/// end-to-end check that the rules work together, and a model for the
/// server's own game loop.
public enum SimulatedLeague {
    public static func run(teamCount: Int, settings: LeagueSettings, seed: UInt64) throws(SimulationError) -> SimulatedLeagueResult {
        let settingsErrors = settings.validationErrors()
        guard settingsErrors.isEmpty else { throw .invalidSettings(settingsErrors) }

        var tournament = MockTournament(seed: seed)
        var generator = SeededGenerator(seed: seed ^ 0xD1CE)
        let leagueID = UUID()
        let unordered = (1...teamCount).map { FantasyTeam(leagueID: leagueID, name: "CPU \($0)", ownerUserID: nil, draftPosition: $0) }
        let teams = Draft.randomDraftPositions(for: unordered, using: &generator)

        // Draft, all auto-picks, before the first game (RULES.md §4).
        var draft = Draft(teams: teams, settings: settings)
        let draftPool = tournament.pool
        let draftSchedule = tournament.schedule
        while !draft.isComplete {
            do throws(DraftError) {
                try draft.autoPick(in: draftPool, schedule: draftSchedule)
            } catch .noEligiblePlayer {
                draft.skipCurrentPick()
            } catch {
                throw .draft(error)
            }
        }

        var rosters = draft.rosters
        var snapshots: [LineupSnapshot] = []
        var waiverRuns = 0
        var awardedClaims = 0

        let beforeFirstGame = (tournament.firstTipOff ?? Date()).addingTimeInterval(-60)
        try setLineups(&rosters, settings: settings, tournament: tournament, at: beforeFirstGame)

        while let event = tournament.advanceToNextEvent() {
            switch event {
            case .tipOff(let game):
                // RULES.md §5.4: where each player sat at tip-off decides how they score.
                snapshots += game.lineupSnapshots(rosters: Array(rosters.values), pool: tournament.pool)

            case .final(let game):
                let schedule = tournament.schedule
                guard game.round != .championship,
                      let unlock = schedule.unlockTime(for: game.round, settings: settings)
                else { continue }

                // The round is over: drops, the claims batch, then lineups (RULES.md §6, §7).
                try dropEliminated(&rosters, settings: settings, tournament: tournament, at: unlock)
                let awarded = try runWaivers(
                    &rosters, teams: teams, isFirstRun: waiverRuns == 0, snapshots: snapshots,
                    settings: settings, tournament: tournament, at: unlock
                )
                waiverRuns += 1
                awardedClaims += awarded
                try setLineups(&rosters, settings: settings, tournament: tournament, at: unlock)
            }
        }

        let scores = settings.teamScores(scoringData(tournament, snapshots))
        let standings = Standings.rank(teams: teams, scores: scores)
        return SimulatedLeagueResult(
            teams: teams, draft: draft, tournament: tournament, rosters: rosters, snapshots: snapshots,
            standings: standings, champions: Standings.champions(standings),
            waiverRuns: waiverRuns, awardedClaims: awardedClaims
        )
    }

    // MARK: - Steps

    private static func setLineups(
        _ rosters: inout [UUID: Roster], settings: LeagueSettings, tournament: MockTournament, at now: Date
    ) throws(SimulationError) {
        let pool = tournament.pool
        let schedule = tournament.schedule
        try apply(&rosters, settings: settings, pool: pool, schedule: schedule, at: now) { roster in
            settings.cpuLineup(for: roster, pool: pool, schedule: schedule, at: now)
        }
    }

    private static func dropEliminated(
        _ rosters: inout [UUID: Roster], settings: LeagueSettings, tournament: MockTournament, at now: Date
    ) throws(SimulationError) {
        let pool = tournament.pool
        let schedule = tournament.schedule
        try apply(&rosters, settings: settings, pool: pool, schedule: schedule, at: now) { roster in
            settings.cpuDropEliminated(from: roster, pool: pool, schedule: schedule, at: now)
        }
    }

    /// Returns the number of claims awarded.
    private static func runWaivers(
        _ rosters: inout [UUID: Roster],
        teams: [FantasyTeam],
        isFirstRun: Bool,
        snapshots: [LineupSnapshot],
        settings: LeagueSettings,
        tournament: MockTournament,
        at now: Date
    ) throws(SimulationError) -> Int {
        let pool = tournament.pool
        let schedule = tournament.schedule
        let owned = Set(rosters.values.flatMap { $0.entries.map(\.playerID) })
        let available = tournament.players.filter { !owned.contains($0.id) }

        let claims = teams.flatMap { team in
            rosters[team.id].map { settings.cpuClaims(for: $0, available: available, pool: pool, schedule: schedule, submittedAt: now) } ?? []
        }
        let scores = settings.teamScores(scoringData(tournament, snapshots))
        let order = Waivers.order(teams: teams, scores: scores, isFirstRun: isFirstRun)
        let result = Waivers.process(claims: claims, order: order, rosters: rosters, pool: pool, settings: settings)

        try apply(&rosters, settings: settings, pool: pool, schedule: schedule, at: now) { roster in
            result.rosters[roster.teamID] ?? roster
        }
        return result.outcomes.values.count(where: { $0 == .awarded })
    }

    /// Applies a change to every roster, checking each result against the
    /// roster rules, the lock rules, and one-team-per-player.
    private static func apply(
        _ rosters: inout [UUID: Roster],
        settings: LeagueSettings,
        pool: PlayerPool,
        schedule: TournamentSchedule,
        at now: Date,
        change: (Roster) -> Roster
    ) throws(SimulationError) {
        var updated = rosters
        for (teamID, roster) in rosters {
            let new = change(roster)
            let lockErrors = schedule.lockViolations(from: roster, to: new, pool: pool, at: now, settings: settings)
            guard lockErrors.isEmpty else { throw .lockViolation(teamID: teamID, errors: lockErrors) }
            let rosterErrors = settings.validationErrors(for: new, players: pool.players)
            guard rosterErrors.isEmpty else { throw .invalidRoster(teamID: teamID, errors: rosterErrors) }
            updated[teamID] = new
        }

        var seen = Set<UUID>()
        for roster in updated.values {
            for entry in roster.entries where !seen.insert(entry.playerID).inserted {
                throw .playerOnMultipleTeams(entry.playerID)
            }
        }
        rosters = updated
    }

    private static func scoringData(_ tournament: MockTournament, _ snapshots: [LineupSnapshot]) -> ScoringData {
        ScoringData(
            ncaaTeams: tournament.ncaaTeams, players: tournament.players, games: tournament.games,
            stats: tournament.stats, snapshots: snapshots
        )
    }
}
