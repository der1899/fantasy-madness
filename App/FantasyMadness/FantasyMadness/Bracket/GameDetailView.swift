import FantasyCore
import Observation
import SwiftUI

/// One bracket game under a league's scoring: both box scores, with the
/// user's players in bold. Follows the tournament channel so live stats and
/// the final show up.
@Observable
final class GameDetailModel {
    let league: LeagueResponse
    let gameID: UUID
    private(set) var detail: GameDetailResponse?
    private(set) var problem: String?

    private let session: Session
    private let live: LiveConnection
    private let leagues: LeagueStore
    private var isStatic = false

    init(league: LeagueResponse, gameID: UUID, session: Session, live: LiveConnection, leagues: LeagueStore) {
        self.league = league
        self.gameID = gameID
        self.session = session
        self.live = live
        self.leagues = leagues
    }

    var myTeamID: UUID? { leagues.myTeam(in: league)?.id }

    func teamName(_ id: UUID) -> String? {
        league.teams.first { $0.id == id }?.name
    }

    func run() async {
        guard !isStatic else { return }
        let updates = live.updates(for: .tournament)
        await reload()
        for await update in updates {
            switch update {
            case .resync, .event(.gameStarted), .event(.gameFinal), .event(.statCorrected):
                await reload()
            case .event:
                break
            }
        }
    }

    func reload() async {
        do {
            detail = try await session.send(.game(gameID, league: league.id))
            problem = nil
        } catch {
            problem = error.message
        }
    }
}

struct GameDetailView: View {
    @State var model: GameDetailModel

    var body: some View {
        List {
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            if let detail = model.detail {
                Section {
                    BracketGameRow(game: detail.game)
                }
                ForEach(detail.teams, id: \.school.id) { team in
                    Section {
                        ForEach(team.players, id: \.player.id) { line in
                            NavigationLink(value: PlayerSelection(id: line.player.id, name: line.player.name)) {
                                GamePlayerRow(line: line, isMine: line.fantasyTeamID != nil && line.fantasyTeamID == model.myTeamID,
                                              owner: line.fantasyTeamID.flatMap(model.teamName))
                            }
                        }
                    } header: {
                        Text("\(team.school.seed) \(team.school.name)")
                    }
                }
                Section {
                } footer: {
                    Text(detail.game.status == .scheduled
                         ? "Bold players are on your roster now."
                         : "Bold players were on your team when the game tipped off.")
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .themedBackground()
        .navigationTitle(model.detail.map { $0.game.teams.map(\.school.name).joined(separator: " vs ") } ?? "Game")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: PlayerSelection.self) { selection in
            PlayerDetailView(league: model.league, playerID: selection.id, name: selection.name)
        }
        .refreshable { await model.reload() }
        .task { await model.run() }
    }
}

/// A player's box score line: fantasy points, the stats behind them, and
/// which fantasy team he counts for.
struct GamePlayerRow: View {
    let line: GamePlayerLine
    let isMine: Bool
    /// The fantasy team he counts for, if any.
    let owner: String?
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            PositionBadge(position: line.position)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(line.player.name)
                        .fontWeight(isMine ? .bold : .regular)
                        .foregroundStyle(.primary)
                    if isMine, let isStarter = line.isStarter {
                        Text(isStarter ? "Starter" : "Bench")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(isStarter ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(isStarter ? AnyShapeStyle(theme.highlight) : AnyShapeStyle(.quaternary), in: .capsule)
                    }
                }
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let points = line.fantasyPoints {
                Text(points.formatted(.number.precision(.fractionLength(1))))
                    .font(.subheadline.monospacedDigit())
                    .fontWeight(isMine ? .bold : .regular)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The box score, then who has him if it isn't the user.
    private var caption: String {
        var parts: [String] = []
        if let stats = line.stats {
            parts.append(stats.boxScoreSummary)
        } else {
            parts.append("No stats yet")
        }
        if !isMine, let owner {
            parts.append(owner)
        }
        return parts.joined(separator: " · ")
    }
}

extension StatLine {
    /// The box score with zero stats left out, e.g. "18 PTS · 7 REB · 2 TO".
    /// A line of all zeros still says "0 PTS".
    var boxScoreSummary: String {
        let parts = [(points, "PTS"), (rebounds, "REB"), (assists, "AST"), (steals, "STL"), (blocks, "BLK"), (turnovers, "TO")]
            .filter { $0.0 != 0 }
            .map { "\($0.0) \($0.1)" }
        return parts.isEmpty ? "0 PTS" : parts.joined(separator: " · ")
    }
}

/// Builds the game model from the environment.
struct GameDetailScreen: View {
    let league: LeagueResponse
    let gameID: UUID
    @Environment(Session.self) private var session
    @Environment(LiveConnection.self) private var live
    @Environment(LeagueStore.self) private var leagues

    var body: some View {
        GameDetailView(model: GameDetailModel(league: league, gameID: gameID, session: session, live: live, leagues: leagues))
    }
}

#if DEBUG
extension GameDetailModel {
    static func preview() -> GameDetailModel {
        let session = Session.preview()
        let league = SampleData.league
        let model = GameDetailModel(league: league, gameID: UUID(), session: session, live: LiveConnection(session: session),
                                    leagues: LeagueStore.preview([league], session: session))
        model.isStatic = true
        let mine = league.teams.first?.id
        func school(_ name: String, _ seed: Int) -> SchoolResponse {
            SchoolResponse(id: UUID(), name: name, seed: seed, region: "East", isEliminated: false)
        }
        let a = school("Oak Harbor Tech", 1), b = school("Lone Pine State", 16)
        func line(_ name: String, _ position: Position, _ points: Int, team: UUID?, starter: Bool?) -> GamePlayerLine {
            GamePlayerLine(player: PlayerReference(id: UUID(), name: name), position: position,
                           stats: StatLine(points: points, rebounds: 6, assists: 3, steals: 1, blocks: 0, turnovers: 2),
                           fantasyPoints: Decimal(points + 8), fantasyTeamID: team, isStarter: starter)
        }
        model.detail = GameDetailResponse(
            game: BracketGame(id: model.gameID, round: .roundOf64, tipOff: Date(), status: .final,
                              teams: [BracketTeam(school: a, score: 81), BracketTeam(school: b, score: 62)], winnerID: a.id),
            teams: [
                GameBoxScoreTeam(school: a, players: [line("Jalen Carter", .pointGuard, 24, team: mine, starter: true),
                                                      line("Sam Okafor", .center, 14, team: league.teams.last?.id, starter: true),
                                                      line("Owen Henderson", .smallForward, 9, team: mine, starter: false)]),
                GameBoxScoreTeam(school: b, players: [line("Miles Lewis", .shootingGuard, 18, team: nil, starter: nil)]),
            ]
        )
        return model
    }
}
#endif

#Preview {
    NavigationStack { GameDetailView(model: .preview()) }
}
