import FantasyCore
import Foundation
import Observation

/// One fantasy team's roster (RULES.md §2, §6): starters, bench, locks, and
/// the points each player has earned. The owner moves players from their
/// position badges, each move saved right away, and drops players. Follows
/// live updates so the roster stays current.
@Observable
final class TeamModel {
    let league: LeagueResponse
    let teamID: UUID
    private(set) var team: TeamDetailResponse?
    /// Points and lineup for each scoring round so far.
    private(set) var rounds: [TeamRoundResponse] = []
    private(set) var problem: String?
    private(set) var isSaving = false

    private let session: Session
    private let live: LiveConnection
    private let leagues: LeagueStore
    private var isStatic = false

    init(league: LeagueResponse, teamID: UUID, session: Session, live: LiveConnection, leagues: LeagueStore) {
        self.league = league
        self.teamID = teamID
        self.session = session
        self.live = live
        self.leagues = leagues
    }

    var isMine: Bool { leagues.myTeam(in: league)?.id == teamID }

    /// Rosters only change once the league is active (RULES.md §6).
    var canEdit: Bool { isMine && league.status == .active }

    /// Lineup moves for a player's badge; none while a move is saving or
    /// when the user can't edit.
    func moves(for playerID: UUID) -> [LineupMove] {
        guard canEdit, !isSaving, let team else { return [] }
        return LineupDraft(team: team).moves(for: playerID, settings: league.settings, teamID: teamID)
    }

    /// Why a player's badge has no moves; `nil` when it has some, or when the
    /// user can't edit (their badges stay plain).
    func noMovesMessage(for playerID: UUID) -> String? {
        guard canEdit, !isSaving, let team, moves(for: playerID).isEmpty else { return nil }
        return LineupDraft(team: team).noMovesMessage(for: playerID)
    }

    /// Why an empty starter slot's badge has no moves.
    func noMovesMessage(intoEmpty slot: Int) -> String? {
        guard canEdit, !isSaving, let team, moves(intoEmpty: slot).isEmpty else { return nil }
        return LineupDraft(team: team).noMovesMessage(intoEmpty: slot)
    }

    /// Moves for an empty starter slot's badge.
    func moves(intoEmpty slot: Int) -> [LineupMove] {
        guard canEdit, !isSaving, let team else { return [] }
        return LineupDraft(team: team).moves(intoEmpty: slot, settings: league.settings, teamID: teamID)
    }

    // MARK: - Loading and live updates

    func run() async {
        guard !isStatic else { return }
        let updates = live.updates(for: .league(league.id))
        await reload()
        for await update in updates {
            switch update {
            case .resync:
                await reload()
            case .event(.rosterChanged(let changed)) where changed == teamID:
                await reload()
            case .event(.lineupsUnlocked), .event(.standingsChanged):
                await reload()
            case .event:
                break
            }
        }
    }

    func reload() async {
        do {
            team = try await session.send(.team(teamID, league: league.id))
            rounds = try await session.send(.teamRounds(teamID, league: league.id)).rounds
            problem = nil
        } catch {
            problem = error.message
        }
    }

    // MARK: - Editing

    /// Shows the move right away and saves it; a refused move goes back and
    /// says why.
    func apply(_ move: LineupMove) async {
        guard canEdit, !isSaving, let before = team else { return }
        isSaving = true
        defer { isSaving = false }
        team = move.lineup.applied(to: before)
        do {
            team = try await session.send(.setLineup(move.lineup.request, team: teamID, league: league.id))
            problem = nil
        } catch {
            team = before
            problem = error.message
        }
    }

    /// Drops a player who isn't locked (RULES.md §6, §7).
    func drop(_ player: PlayerSummary) async {
        isSaving = true
        defer { isSaving = false }
        do {
            team = try await session.send(.drop(player.id, team: teamID, league: league.id))
            problem = nil
        } catch {
            problem = error.message
        }
    }
}

#if DEBUG
extension TeamModel {
    static func preview() -> TeamModel {
        let session = Session.preview()
        var league = SampleData.draftingLeague
        league.status = .active
        let leagues = LeagueStore.preview([league], session: session)
        let mine = league.teams[0].id
        let model = TeamModel(league: league, teamID: mine, session: session, live: LiveConnection(session: session), leagues: leagues)
        model.isStatic = true
        model.team = SampleData.team(id: mine)
        model.rounds = SampleData.rounds(for: model.team)
        return model
    }
}
#endif
