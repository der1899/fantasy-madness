import FantasyCore
import Foundation
import Observation

/// One fantasy team's roster (RULES.md §2, §6): starters, bench, locks, and
/// the points each player has earned. The owner can edit the lineup and drop
/// players. Follows live updates so the roster stays current.
@Observable
final class TeamModel {
    let league: LeagueResponse
    let teamID: UUID
    private(set) var team: TeamDetailResponse?
    /// The lineup being edited; `nil` when not editing.
    var draft: LineupDraft?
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

    var draftProblems: [String] {
        draft?.problems(settings: league.settings, teamID: teamID) ?? []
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
            problem = nil
            // Someone else's change (a claim, the batch) replaces any edit in progress.
            if let team, draft != nil, draft?.players.map(\.player.id).sorted(by: uuidOrder) != team.players.map(\.player.id).sorted(by: uuidOrder) {
                draft = LineupDraft(team: team)
            }
        } catch {
            problem = error.message
        }
    }

    // MARK: - Editing

    func startEditing() {
        guard let team, canEdit else { return }
        draft = LineupDraft(team: team)
        problem = nil
    }

    func cancelEditing() {
        draft = nil
        problem = nil
    }

    func saveLineup() async {
        guard let draft else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            team = try await session.send(.setLineup(draft.request, team: teamID, league: league.id))
            self.draft = nil
            problem = nil
        } catch {
            problem = error.message
        }
    }

    /// Drops a player who isn't locked (RULES.md §6, §7).
    func drop(_ player: PlayerSummary) async {
        isSaving = true
        defer { isSaving = false }
        do {
            team = try await session.send(.drop(player.id, team: teamID, league: league.id))
            draft = nil
            problem = nil
        } catch {
            problem = error.message
        }
    }

    private func uuidOrder(_ a: UUID, _ b: UUID) -> Bool { a.uuidString < b.uuidString }
}

#if DEBUG
extension TeamModel {
    static func preview(editing: Bool = false) -> TeamModel {
        let session = Session.preview()
        var league = SampleData.draftingLeague
        league.status = .active
        let leagues = LeagueStore.preview([league], session: session)
        let mine = league.teams[0].id
        let model = TeamModel(league: league, teamID: mine, session: session, live: LiveConnection(session: session), leagues: leagues)
        model.isStatic = true
        model.team = SampleData.team(id: mine)
        if editing { model.startEditing() }
        return model
    }
}
#endif
