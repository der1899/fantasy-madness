import FantasyCore
import Foundation
import Observation

/// The league's player pool (RULES.md §3, §7): search and filter every
/// player, and pick up free agents for the user's team, by instant add or
/// waiver claim. Follows live updates so ownership stays current.
@Observable
final class PlayersModel {
    /// Which players the list shows.
    enum Ownership: String, CaseIterable, Identifiable {
        case freeAgents = "Free Agents"
        case all = "All"
        case owned = "On Rosters"
        var id: Self { self }

        var available: Bool? {
            switch self {
            case .freeAgents: true
            case .all: nil
            case .owned: false
            }
        }
    }

    /// What tapping Add would do for a player.
    enum Pickup: Equatable {
        /// Instant add into an open spot.
        case add
        /// Instant add, but a player has to be dropped to make room.
        case addWithDrop
        /// In a drop wait: waiver claim only (RULES.md §7).
        case claim
        /// Owned, eliminated, or rosters can't change yet.
        case unavailable
    }

    let league: LeagueResponse
    var ownership = Ownership.freeAgents
    var query = PlayerQuery(available: true, eliminated: false)
    private(set) var players: [PlayerSummary] = []
    private(set) var total = 0
    /// The user's own roster, for open spots and choosing who to drop.
    private(set) var myTeam: TeamDetailResponse?
    private(set) var problem: String?
    /// Shown after a successful add or claim.
    private(set) var notice: String?
    private(set) var isWorking = false

    private let session: Session
    private let live: LiveConnection
    private let leagues: LeagueStore
    private var isStatic = false

    init(league: LeagueResponse, session: Session, live: LiveConnection, leagues: LeagueStore) {
        self.league = league
        self.session = session
        self.live = live
        self.leagues = leagues
    }

    var hasMore: Bool { players.count < total }

    var filters: PlayerQuery {
        var filters = query
        filters.available = ownership.available
        filters.offset = 0
        return filters
    }

    func teamName(_ id: UUID?) -> String? {
        guard let id else { return nil }
        return league.teams.first { $0.id == id }?.name
    }

    func pickup(for player: PlayerSummary) -> Pickup {
        guard league.status == .active, let myTeam, player.fantasyTeamID == nil, !player.school.isEliminated else { return .unavailable }
        if player.isClaimOnly { return .claim }
        return myTeam.openSpots > 0 ? .add : .addWithDrop
    }

    /// Players the user could drop to make room: unlocked ones (RULES.md §6),
    /// bench first, then the lowest projected.
    var droppable: [RosterPlayer] {
        (myTeam?.players.filter { !$0.isLocked } ?? []).sorted {
            ($0.starterIndex != nil ? 1 : 0, $0.player.projectedTournamentPoints) < ($1.starterIndex != nil ? 1 : 0, $1.player.projectedTournamentPoints)
        }
    }

    // MARK: - Loading and live updates

    func run() async {
        guard !isStatic else { return }
        let updates = live.updates(for: .league(league.id))
        await reload()
        for await update in updates {
            switch update {
            case .resync, .event(.rosterChanged), .event(.waiversProcessed), .event(.lineupsUnlocked):
                await reload()
            case .event:
                break
            }
        }
    }

    func reload() async {
        await loadPlayers()
        await loadMyTeam()
    }

    func loadPlayers() async {
        guard !isStatic else { return }
        do {
            let page = try await session.send(.players(league: league.id, filters))
            players = page.players
            total = page.total
            problem = nil
        } catch {
            problem = error.message
        }
    }

    func loadMore() async {
        guard hasMore, !isStatic else { return }
        var next = filters
        next.offset = players.count
        do {
            let page = try await session.send(.players(league: league.id, next))
            let known = Set(players.map(\.id))
            players += page.players.filter { !known.contains($0.id) }
            total = page.total
        } catch {
            problem = error.message
        }
    }

    private func loadMyTeam() async {
        guard let mine = leagues.myTeam(in: league), league.status != .setup else { return }
        myTeam = try? await session.send(.team(mine.id, league: league.id))
    }

    // MARK: - Picking up players

    /// An instant add, dropping `drop` if there's no open spot (RULES.md §7).
    func add(_ player: PlayerSummary, dropping drop: PlayerSummary? = nil) async {
        guard let mine = leagues.myTeam(in: league) else { return }
        await perform { () async throws(APIClientError) in
            myTeam = try await session.send(.add(AddPlayerRequest(playerID: player.id, dropPlayerID: drop?.id), team: mine.id, league: league.id))
            notice = drop.map { "Added \(player.name) and dropped \($0.name)." } ?? "Added \(player.name)."
        }
    }

    /// A waiver claim, decided in the next claims batch (RULES.md §7).
    func claim(_ player: PlayerSummary, dropping drop: PlayerSummary? = nil) async {
        await perform { () async throws(APIClientError) in
            _ = try await session.send(.submitClaim(AddPlayerRequest(playerID: player.id, dropPlayerID: drop?.id), league: league.id))
            notice = "Claim submitted for \(player.name). Claims are decided when the next round unlocks; see More › Waivers."
        }
    }

    func clearNotice() {
        notice = nil
    }

    private func perform(_ action: () async throws(APIClientError) -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await action()
            problem = nil
        } catch {
            problem = error.message
            notice = nil
        }
        await loadPlayers()
    }
}

#if DEBUG
extension PlayersModel {
    static func preview() -> PlayersModel {
        let session = Session.preview()
        var league = SampleData.draftingLeague
        league.status = .active
        let model = PlayersModel(league: league, session: session, live: LiveConnection(session: session),
                                 leagues: LeagueStore.preview([league], session: session))
        model.isStatic = true
        var players = SampleData.players
        players[1].fantasyTeamID = league.teams[1].id
        players[2].isClaimOnly = true
        model.players = players
        model.total = 40
        model.myTeam = SampleData.team(id: league.teams[0].id)
        return model
    }
}
#endif
