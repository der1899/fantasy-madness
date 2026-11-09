import FantasyCore
import Observation
import SwiftUI

/// The tournament bracket, the same for every league. Follows the
/// tournament channel so tip-offs and finals show up as they happen.
@Observable
final class BracketModel {
    private(set) var bracket: BracketResponse?
    private(set) var problem: String?
    /// The round on screen; starts at the current one.
    var round: TournamentRound?

    private let session: Session
    private let live: LiveConnection
    private var isStatic = false

    init(session: Session, live: LiveConnection) {
        self.session = session
        self.live = live
    }

    var rounds: [TournamentRound] { bracket?.rounds.map(\.round) ?? [] }

    var games: [BracketGame] {
        round.map(games(in:)) ?? []
    }

    func games(in round: TournamentRound) -> [BracketGame] {
        bracket?.rounds.first { $0.round == round }?.games ?? []
    }

    /// Moves to the round `offset` away from the one on screen, if there is one.
    func step(_ offset: Int) {
        guard let round, let index = rounds.firstIndex(of: round), rounds.indices.contains(index + offset) else { return }
        self.round = rounds[index + offset]
    }

    /// The earliest round with a game that isn't final; the last round once
    /// everything is.
    var currentRound: TournamentRound? {
        bracket?.rounds.first { $0.games.contains { $0.status != .final } }?.round ?? bracket?.rounds.last?.round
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
            let wasOnCurrent = round == nil || round == currentRound
            bracket = try await session.send(.bracket)
            problem = nil
            // Follow the tournament forward unless the user is looking at another round.
            if wasOnCurrent { round = currentRound }
        } catch {
            problem = error.code == APIErrorCode.noTournament ? "No tournament is loaded yet. Load one from More › Simulation." : error.message
        }
    }
}

/// How the Bracket tab shows rounds, picked in More › Appearance.
enum BracketLayout: String, CaseIterable, Identifiable {
    /// One round per page; swipe sideways to change rounds.
    case swipe
    /// The original list with a round menu.
    case classic

    var id: Self { self }

    static let storageKey = "bracketLayout"

    var label: String {
        switch self {
        case .swipe: "Swipe Between Rounds"
        case .classic: "Classic (Round Menu)"
        }
    }
}

struct BracketView: View {
    @State var model: BracketModel
    let league: LeagueResponse
    @AppStorage(BracketLayout.storageKey) private var layout = BracketLayout.swipe

    var body: some View {
        Group {
            if model.rounds.isEmpty {
                List {
                    if let problem = model.problem {
                        Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .refreshable { await model.reload() }
            } else {
                switch layout {
                case .swipe: pages
                case .classic: classicList
                }
            }
        }
        .themedBackground()
        .navigationDestination(for: GameSelection.self) { selection in
            GameDetailScreen(league: league, gameID: selection.id)
        }
        .task { await model.run() }
    }

    // MARK: - Swipe layout

    private var pages: some View {
        VStack(spacing: 0) {
            roundHeader
            TabView(selection: $model.round) {
                ForEach(model.rounds, id: \.self) { round in
                    List {
                        if let problem = model.problem {
                            Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                        }
                        gamesSection(model.games(in: round), round: round)
                    }
                    .themedBackground()
                    .refreshable { await model.reload() }
                    .tag(Optional(round))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
    }

    /// The round on screen, with arrows for anyone who'd rather not swipe.
    private var roundHeader: some View {
        let index = model.round.flatMap { model.rounds.firstIndex(of: $0) } ?? 0
        return HStack {
            Button("Previous Round", systemImage: "chevron.left") { withAnimation { model.step(-1) } }
                .disabled(index == 0)
                .accessibilityIdentifier("previousRound")
            Spacer()
            VStack(spacing: 2) {
                Text(model.round?.label ?? "")
                    .font(.headline)
                Text("Round \(index + 1) of \(model.rounds.count) · swipe for more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button("Next Round", systemImage: "chevron.right") { withAnimation { model.step(1) } }
                .disabled(index >= model.rounds.count - 1)
                .accessibilityIdentifier("nextRound")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    // MARK: - Classic layout

    private var classicList: some View {
        List {
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }
            Section {
                Picker("Round", selection: $model.round) {
                    ForEach(model.rounds, id: \.self) { Text($0.label).tag(Optional($0)) }
                }
                .pickerStyle(.menu)
            }
            if let round = model.round {
                gamesSection(model.games, round: round)
            }
        }
        .refreshable { await model.reload() }
    }

    // MARK: - Games

    private func gamesSection(_ games: [BracketGame], round: TournamentRound) -> some View {
        Section {
            ForEach(games, id: \.id) { game in
                NavigationLink(value: GameSelection(id: game.id)) {
                    BracketGameRow(game: game)
                }
            }
        } footer: {
            if round == .firstFour {
                Text("First Four winners join the Round of 64.")
            }
        }
    }
}

/// A bracket game to open.
struct GameSelection: Hashable {
    let id: UUID
}

struct BracketGameRow: View {
    let game: BracketGame
    @ScaledMetric(relativeTo: .caption) private var seedWidth = 20.0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                status
                Spacer()
                if let region = game.teams.first?.school.region, game.round < .finalFour {
                    Text(region).font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(game.teams, id: \.school.id) { team in
                HStack {
                    Text("\(team.school.seed)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: seedWidth, alignment: .trailing)
                    Text(team.school.name)
                        .fontWeight(game.winnerID == team.school.id ? .bold : .regular)
                        .foregroundStyle(game.winnerID != nil && game.winnerID != team.school.id ? .secondary : .primary)
                    Spacer()
                    if let score = team.score {
                        Text("\(score)").font(.body.monospacedDigit().weight(game.winnerID == team.school.id ? .bold : .regular))
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var status: some View {
        switch game.status {
        case .scheduled:
            Text(game.tipOff.formatted(date: .abbreviated, time: .shortened))
                .font(.caption).foregroundStyle(.secondary)
        case .inProgress:
            Label("Live", systemImage: "dot.radiowaves.left.and.right")
                .font(.caption.weight(.semibold)).foregroundStyle(.red)
        case .final:
            Text("Final").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
    }
}

/// Builds the bracket model from the environment. Games open under
/// `league`'s scoring.
struct BracketScreen: View {
    let league: LeagueResponse
    @Environment(Session.self) private var session
    @Environment(LiveConnection.self) private var live

    var body: some View {
        BracketView(model: BracketModel(session: session, live: live), league: league)
    }
}

#if DEBUG
extension BracketModel {
    static func preview() -> BracketModel {
        let session = Session.preview()
        let model = BracketModel(session: session, live: LiveConnection(session: session))
        model.isStatic = true
        func school(_ name: String, _ seed: Int) -> SchoolResponse {
            SchoolResponse(id: UUID(), name: name, seed: seed, region: "East", isEliminated: false)
        }
        let a = school("Oak Harbor Tech", 1), b = school("Lone Pine State", 16), c = school("Silver Lake College", 8), d = school("Redstone A&M", 9)
        let games = [
            BracketGame(id: UUID(), round: .roundOf64, tipOff: Date(), status: .final,
                        teams: [BracketTeam(school: a, score: 81), BracketTeam(school: b, score: 62)], winnerID: a.id),
            BracketGame(id: UUID(), round: .roundOf64, tipOff: Date(), status: .inProgress,
                        teams: [BracketTeam(school: c, score: 40), BracketTeam(school: d, score: 44)], winnerID: nil),
        ]
        model.bracket = BracketResponse(rounds: [BracketResponse.Round(round: .roundOf64, games: games)])
        model.round = .roundOf64
        return model
    }
}
#endif

#Preview {
    NavigationStack { BracketView(model: .preview(), league: SampleData.league).navigationTitle("Bracket") }
}
