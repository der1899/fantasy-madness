import FantasyCore
import Foundation
import Observation

/// The user's leagues and which one the tabs show.
///
/// Every change goes to the server and the league is replaced with the
/// server's answer; nothing here is the source of truth. Failures go through
/// `Session.handle(_:)`, so an expired login signs out from anywhere.
@Observable
final class LeagueStore {
    enum Sheet: String, Identifiable {
        case create, join
        var id: Self { self }
    }

    private static let selectedKey = "selectedLeagueID"

    private(set) var leagues: [LeagueResponse] = []
    private(set) var hasLoaded = false
    /// Why the last load failed, if it did.
    private(set) var loadError: String?
    /// The create or join sheet, opened from the league switcher.
    var sheet: Sheet?

    var selectedID: UUID? {
        didSet { defaults.set(selectedID?.uuidString, forKey: Self.selectedKey) }
    }

    private let session: Session
    private let defaults: UserDefaults

    init(session: Session, defaults: UserDefaults = .standard) {
        self.session = session
        self.defaults = defaults
        self.selectedID = defaults.string(forKey: Self.selectedKey).flatMap(UUID.init(uuidString:))
    }

    var selected: LeagueResponse? {
        leagues.first { $0.id == selectedID }
    }

    // MARK: - Who's who

    func isCommissioner(of league: LeagueResponse) -> Bool {
        league.commissionerUserID == session.user?.id
    }

    func myTeam(in league: LeagueResponse) -> TeamResponse? {
        league.teams.first { $0.ownerUserID != nil && $0.ownerUserID == session.user?.id }
    }

    // MARK: - Loading

    /// Loads every league, keeping the selection if it's still there.
    func load() async {
        do {
            leagues = try await send(.leagues)
            loadError = nil
            if selected == nil { selectedID = leagues.first?.id }
        } catch {
            loadError = error.message
        }
        hasLoaded = true
    }

    /// Reloads one league, e.g. to see who has joined.
    func refresh(_ id: UUID) async throws(APIClientError) {
        replace(try await send(.league(id)))
    }

    // MARK: - Creating and joining

    @discardableResult
    func create(_ request: CreateLeagueRequest) async throws(APIClientError) -> LeagueResponse {
        let league = try await send(.createLeague(request))
        replace(league)
        selectedID = league.id
        return league
    }

    func previewInvite(code: String) async throws(APIClientError) -> InvitePreviewResponse {
        try await send(.invitePreview(code: code))
    }

    @discardableResult
    func join(code: String, teamName: String) async throws(APIClientError) -> LeagueResponse {
        let league = try await send(.join(code: code, JoinLeagueRequest(teamName: teamName)))
        replace(league)
        selectedID = league.id
        return league
    }

    // MARK: - Commissioner actions

    func updateSettings(_ settings: LeagueSettings, for id: UUID) async throws(APIClientError) {
        replace(try await send(.updateSettings(settings, league: id)))
    }

    func fillWithCPUTeams(_ id: UUID) async throws(APIClientError) {
        replace(try await send(.fillWithCPUTeams(league: id)))
    }

    func newInviteCode(_ id: UUID) async throws(APIClientError) {
        replace(try await send(.newInviteCode(league: id)))
    }

    /// Starts the draft, then reloads the league to pick up its new status
    /// and draft order.
    func startDraft(_ id: UUID) async throws(APIClientError) {
        _ = try await send(.startDraft(league: id))
        try await refresh(id)
    }

    // MARK: - Helpers

    private func send<Response>(_ endpoint: Endpoint<Response>) async throws(APIClientError) -> Response {
        do {
            return try await session.api.send(endpoint)
        } catch {
            session.handle(error)
            throw error
        }
    }

    private func replace(_ league: LeagueResponse) {
        if let index = leagues.firstIndex(where: { $0.id == league.id }) {
            leagues[index] = league
        } else {
            leagues.append(league)
            leagues.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }
}

#if DEBUG
extension LeagueStore {
    /// A store for previews with the given leagues already loaded.
    static func preview(_ leagues: [LeagueResponse] = [SampleData.league], session: Session = .preview()) -> LeagueStore {
        let store = LeagueStore(session: session, defaults: UserDefaults(suiteName: "preview") ?? .standard)
        store.leagues = leagues
        store.selectedID = leagues.first?.id
        store.hasLoaded = true
        return store
    }
}
#endif
