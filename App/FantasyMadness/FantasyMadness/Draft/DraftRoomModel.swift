import FantasyCore
import Foundation
import Observation

/// The draft room for one league (RULES.md §4): loads the draft and the best
/// available players over REST, then follows live updates on the league
/// channel. A resync (first subscribe, reconnect, or a missed update) reloads
/// everything.
@Observable
final class DraftRoomModel {
    let league: LeagueResponse
    private(set) var draft: DraftResponse?
    private(set) var players: [PlayerSummary] = []
    /// Filters for the available players list. Only players the user's team
    /// could draft show (RULES.md §4).
    var query = PlayerQuery(available: true)
    /// The positions the user's team can still fill once its bench is full;
    /// `nil` while any position fits.
    private(set) var openPositions: [Position]?
    private(set) var problem: String?
    private(set) var isPicking = false

    private let session: Session
    private let live: LiveConnection
    private let leagues: LeagueStore
    /// Previews show fixed content and never touch the network.
    private var isStatic = false

    /// Fewer available players than this and the list reloads to refill.
    static let refillThreshold = 15

    init(league: LeagueResponse, session: Session, live: LiveConnection, leagues: LeagueStore) {
        self.league = league
        self.session = session
        self.live = live
        self.leagues = leagues
        query.fitsTeam = leagues.myTeam(in: league)?.id
    }

    /// The position filters worth offering: all of them while any position
    /// fits, otherwise only the open ones.
    var filterPositions: [Position] {
        let all = league.settings.lineupMode.filterPositions
        guard let openPositions else { return all }
        return all.filter(openPositions.contains)
    }

    // MARK: - Who's picking

    var myTeamID: UUID? { leagues.myTeam(in: league)?.id }
    var isCommissioner: Bool { leagues.isCommissioner(of: league) }

    var isMyTurn: Bool {
        guard let current = draft?.currentPick else { return false }
        return current.teamID == myTeamID
    }

    func teamName(_ id: UUID) -> String {
        (draft?.teams ?? league.teams).first { $0.id == id }?.name ?? "Unknown team"
    }

    /// Every slot in the snake draft, in order.
    var order: [DraftSlot] {
        guard let draft else { return [] }
        let teams = draft.teams.compactMap { team in
            team.draftPosition.map { FantasyTeam(id: team.id, leagueID: league.id, name: team.name, ownerUserID: team.ownerUserID, draftPosition: $0) }
        }
        return Draft.snakeOrder(teams: teams, rounds: draft.rounds)
    }

    /// How many slots "Up Next" shows.
    static let upcomingCount = 3

    /// The next few slots after the one on the clock.
    var upcoming: [DraftSlot] {
        guard let current = draft?.currentPick else { return [] }
        return Array(order.drop { $0.overall <= current.overall }.prefix(Self.upcomingCount))
    }

    /// How many picks until the user is on the clock: 0 means now, `nil`
    /// means no more picks.
    var picksUntilMyTurn: Int? {
        guard let current = draft?.currentPick, let myTeamID else { return nil }
        return order.first { $0.overall >= current.overall && $0.teamID == myTeamID }.map { $0.overall - current.overall }
    }

    /// The league's teams in draft order.
    var draftTeams: [TeamResponse] {
        (draft?.teams ?? league.teams).sorted { ($0.draftPosition ?? .max) < ($1.draftPosition ?? .max) }
    }

    /// A team's picks so far, skipped picks left out.
    func picks(for teamID: UUID) -> [DraftPickResponse] {
        draft?.picks.filter { $0.slot.teamID == teamID && $0.playerID != nil } ?? []
    }

    // MARK: - Loading and live updates

    /// Runs while the draft room is on screen.
    func run() async {
        guard !isStatic else { return }
        let updates = live.updates(for: .league(league.id))
        await reload()
        for await update in updates {
            switch update {
            case .resync: await reload()
            case .event(let event): await apply(event)
            }
        }
    }

    func reload() async {
        do {
            draft = try await send(.draft(league: league.id))
            problem = nil
        } catch {
            problem = error.message
        }
        await loadPlayers()
    }

    func loadPlayers() async {
        guard !isStatic else { return }
        do {
            let response = try await send(.players(league: league.id, query))
            players = response.players
            openPositions = response.openPositions
            // A filter for a position the team can't fill anymore would show nobody.
            if let position = query.position, !filterPositions.contains(position) { query.position = nil }
        } catch {
            problem = error.message
        }
    }

    func apply(_ event: LiveEvent) async {
        switch event {
        case .pickMade(let pick):
            record(pick)
            if let playerID = pick.playerID {
                players.removeAll { $0.id == playerID }
                // The user's own pick can change who fits their roster.
                if pick.slot.teamID == myTeamID || players.count < Self.refillThreshold { await loadPlayers() }
            }
        case .onTheClock(let slot, let deadline):
            draft?.currentPick = slot
            draft?.pickDeadline = deadline
        case .draftComplete:
            draft?.currentPick = nil
            draft?.pickDeadline = nil
            draft?.isComplete = true
            draft?.status = .active
            // The league is active now; the tabs move on to standings.
            try? await leagues.refresh(league.id)
        case .draftStarted:
            await reload()
        case .leagueReset:
            try? await leagues.refresh(league.id)
        default:
            break
        }
    }

    // MARK: - Picking

    func pick(_ player: PlayerSummary) async {
        isPicking = true
        defer { isPicking = false }
        do {
            draft = try await send(.makePick(player.id, league: league.id))
            players.removeAll { $0.id == player.id }
            problem = nil
            // The pick can change who fits the roster.
            await loadPlayers()
        } catch {
            // Whatever went wrong (someone else picked him, the clock ran
            // out), the server knows best. Reload first so the message stays.
            await reload()
            problem = error.message
        }
    }

    /// Commissioner only (RULES.md §4).
    func forceAutoPick() async {
        isPicking = true
        defer { isPicking = false }
        do {
            draft = try await send(.forceAutoPick(league: league.id))
            problem = nil
            await loadPlayers()
        } catch {
            problem = error.message
        }
    }

    // MARK: - Helpers

    /// Adds or replaces a pick, keeping draft order.
    private func record(_ pick: DraftPickResponse) {
        guard var current = draft else { return }
        if let index = current.picks.firstIndex(where: { $0.slot.overall == pick.slot.overall }) {
            current.picks[index] = pick
        } else {
            current.picks.append(pick)
            current.picks.sort { $0.slot.overall < $1.slot.overall }
        }
        draft = current
    }

    private func send<Response>(_ endpoint: Endpoint<Response>) async throws(APIClientError) -> Response {
        do {
            return try await session.api.send(endpoint)
        } catch {
            session.handle(error)
            throw error
        }
    }
}

#if DEBUG
extension DraftRoomModel {
    static func preview(onTheClock mine: Bool = true) -> DraftRoomModel {
        let session = Session.preview()
        let leagues = LeagueStore.preview([SampleData.draftingLeague], session: session)
        let model = DraftRoomModel(league: SampleData.draftingLeague, session: session, live: LiveConnection(session: session), leagues: leagues)
        model.isStatic = true
        var draft = SampleData.draft
        if !mine, let order = model.orderFor(draft).dropFirst(3).first { draft.currentPick = order }
        model.draft = draft
        model.players = SampleData.players
        return model
    }

    private func orderFor(_ draft: DraftResponse) -> [DraftSlot] {
        self.draft = draft
        return order
    }
}
#endif
