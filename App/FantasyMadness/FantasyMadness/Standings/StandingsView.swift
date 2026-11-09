import FantasyCore
import Observation
import SwiftUI

/// League standings (RULES.md §11): starter points decide the order, bench
/// points break ties. Follows live updates as games finish.
@Observable
final class StandingsModel {
    let league: LeagueResponse
    private(set) var standings: StandingsResponse?
    private(set) var problem: String?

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

    var myTeamID: UUID? { leagues.myTeam(in: league)?.id }

    var champions: [StandingRow] {
        guard let standings else { return [] }
        return standings.rows.filter { standings.champions.contains($0.team.id) }
    }

    func run() async {
        guard !isStatic else { return }
        let updates = live.updates(for: .league(league.id))
        await reload()
        for await update in updates {
            switch update {
            case .resync, .event(.standingsChanged), .event(.rosterChanged), .event(.lineupsUnlocked):
                await reload()
            case .event:
                break
            }
        }
    }

    func reload() async {
        do {
            standings = try await session.send(.standings(league: league.id))
            problem = nil
            // The championship completes the league; pick up its new status.
            if standings?.status != league.status { try? await leagues.refresh(league.id) }
        } catch {
            problem = error.message
        }
    }
}

struct StandingsView: View {
    @State var model: StandingsModel

    var body: some View {
        List {
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            if !model.champions.isEmpty {
                Section {
                    Label {
                        VStack(alignment: .leading) {
                            Text(model.champions.count == 1 ? "Champion" : "Co-Champions (tie)")
                                .font(.caption.weight(.semibold))
                                .textCase(.uppercase)
                                .foregroundStyle(.secondary)
                            Text(model.champions.map(\.team.name).formatted(.list(type: .and)))
                                .font(.title3.weight(.bold))
                        }
                    } icon: {
                        Image(systemName: "trophy.fill").foregroundStyle(.yellow).font(.title)
                    }
                    .padding(.vertical, 4)
                }
            }
            if let standings = model.standings {
                Section {
                    ForEach(standings.rows, id: \.team.id) { row in
                        NavigationLink(value: row) {
                            StandingRowView(row: row, isMine: row.team.id == model.myTeamID)
                        }
                    }
                } footer: {
                    Text("Starter points decide the standings; bench points break ties. \"Left\" is projected points still to come from current starters.")
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .themedBackground()
        .navigationDestination(for: StandingRow.self) { row in
            StandingTeamScreen(league: model.league, row: row)
        }
        .refreshable { await model.reload() }
        .task { await model.run() }
    }
}

struct StandingRowView: View {
    let row: StandingRow
    let isMine: Bool
    @ScaledMetric(relativeTo: .title3) private var rankWidth = 32.0
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Text("\(row.rank)")
                .font(.title3.weight(.bold).monospacedDigit())
                .frame(minWidth: rankWidth)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(row.team.name).font(.body.weight(isMine ? .bold : .regular))
                    if isMine { Text("You").font(.caption).foregroundStyle(theme.highlight) }
                }
                Text("\(row.playersAlive) alive · \(points(row.projectedPointsRemaining)) left · bench \(points(row.benchPoints))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(points(row.starterPoints))
                .font(.headline.monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }

    private func points(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }
}

/// A team from the standings: its points by round, then its roster.
struct StandingTeamScreen: View {
    let league: LeagueResponse
    let row: StandingRow
    @Environment(Session.self) private var session
    @Environment(LiveConnection.self) private var live
    @Environment(LeagueStore.self) private var leagues

    var body: some View {
        TeamView(model: TeamModel(league: league, teamID: row.team.id, session: session, live: live, leagues: leagues),
                 rounds: row.pointsByRound, fallbackTitle: row.team.name)
    }
}

/// Builds the standings model from the environment.
struct StandingsScreen: View {
    let league: LeagueResponse
    @Environment(Session.self) private var session
    @Environment(LiveConnection.self) private var live
    @Environment(LeagueStore.self) private var leagues

    var body: some View {
        StandingsView(model: StandingsModel(league: league, session: session, live: live, leagues: leagues))
            .id("\(league.id)-\(league.status)")
    }
}

#if DEBUG
extension StandingsModel {
    static func preview(complete: Bool = false) -> StandingsModel {
        let session = Session.preview()
        var league = SampleData.draftingLeague
        league.status = complete ? .complete : .active
        let model = StandingsModel(league: league, session: session, live: LiveConnection(session: session),
                                   leagues: LeagueStore.preview([league], session: session))
        model.isStatic = true
        let rows = league.teams.enumerated().map { index, team in
            StandingRow(rank: index + 1, team: team, starterPoints: Decimal(310 - index * 37), benchPoints: Decimal(80 - index * 9),
                        pointsByRound: [RoundPoints(round: .roundOf64, starterPoints: Decimal(150 - index * 20), benchPoints: 40),
                                        RoundPoints(round: .roundOf32, starterPoints: Decimal(160 - index * 17), benchPoints: 40)],
                        playersAlive: 8 - index, projectedPointsRemaining: complete ? 0 : Decimal(220 - index * 30))
        }
        model.standings = StandingsResponse(status: league.status, rows: rows, champions: complete ? [rows[0].team.id] : [])
        return model
    }
}
#endif

#Preview("In progress") {
    NavigationStack { StandingsView(model: .preview()).navigationTitle("Standings") }
}

#Preview("Complete") {
    NavigationStack { StandingsView(model: .preview(complete: true)).navigationTitle("Standings") }
}
