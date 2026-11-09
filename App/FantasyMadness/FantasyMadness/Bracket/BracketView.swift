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
        bracket?.rounds.first { $0.round == round }?.games ?? []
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

struct BracketView: View {
    @State var model: BracketModel

    var body: some View {
        List {
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }
            if !model.rounds.isEmpty {
                Section {
                    Picker("Round", selection: $model.round) {
                        ForEach(model.rounds, id: \.self) { Text($0.label).tag(Optional($0)) }
                    }
                    .pickerStyle(.menu)
                }
                Section {
                    ForEach(model.games, id: \.id) { game in
                        BracketGameRow(game: game)
                    }
                } footer: {
                    if model.round == .firstFour {
                        Text("First Four winners join the Round of 64.")
                    }
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .themedBackground()
        .refreshable { await model.reload() }
        .task { await model.run() }
    }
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

/// Builds the bracket model from the environment.
struct BracketScreen: View {
    @Environment(Session.self) private var session
    @Environment(LiveConnection.self) private var live

    var body: some View {
        BracketView(model: BracketModel(session: session, live: live))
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
    NavigationStack { BracketView(model: .preview()).navigationTitle("Bracket") }
}
