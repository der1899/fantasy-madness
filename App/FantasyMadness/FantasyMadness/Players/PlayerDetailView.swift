import FantasyCore
import SwiftUI

/// Everything about one player: details, who has him, and his tournament
/// game log with fantasy points under this league's settings.
struct PlayerDetailView: View {
    let league: LeagueResponse
    let playerID: UUID
    var name: String?

    @Environment(Session.self) private var session
    @State private var detail: PlayerDetailResponse?
    @State private var problem: String?

    var body: some View {
        Form {
            if let detail {
                Section {
                    LabeledContent("Fantasy team", value: owner(detail.player))
                    if detail.player.isClaimOnly {
                        Label("Recently dropped: waiver claim only for now.", systemImage: "clock")
                    }
                }
                PlayerSummaryDetails(player: detail.player)
                if !detail.pointsByTeam.isEmpty {
                    PointsByTeamSection(points: detail.pointsByTeam)
                }
                GameLogSection(entries: detail.gameLog)
            } else if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .themedBackground()
        .navigationTitle(detail?.player.name ?? name ?? "Player")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { if detail == nil { await load() } }
    }

    private func load() async {
        do {
            detail = try await session.send(.player(playerID, league: league.id))
            problem = nil
        } catch {
            problem = error.message
        }
    }

    private func owner(_ player: PlayerSummary) -> String {
        guard let teamID = player.fantasyTeamID else { return "Free agent" }
        return league.teams.first { $0.id == teamID }?.name ?? "Another team"
    }
}

/// What a player has scored for each fantasy team, starting and on the bench.
struct PointsByTeamSection: View {
    let points: [PlayerTeamPoints]

    var body: some View {
        Section {
            ForEach(points, id: \.teamID) { team in
                LabeledContent(team.teamName) {
                    Text("\(team.starterPoints.formatted(.number.precision(.fractionLength(1)))) · bench \(team.benchPoints.formatted(.number.precision(.fractionLength(1))))")
                        .monospacedDigit()
                }
            }
        } header: {
            Text("Fantasy Points by Team")
        } footer: {
            Text("Points he scored while starting count for the team; bench points only break ties.")
        }
    }
}

/// A player's tournament games: opponent, box score, and fantasy points.
struct GameLogSection: View {
    let entries: [GameLogEntry]

    var body: some View {
        Section {
            if entries.isEmpty {
                Text("No tournament games yet.").foregroundStyle(.secondary)
            }
            ForEach(entries, id: \.gameID) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(entry.round.label) vs \(entry.opponent.name)")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        if let points = entry.fantasyPoints {
                            Text(points.formatted(.number.precision(.fractionLength(1))))
                                .font(.headline.monospacedDigit())
                        } else if entry.stats != nil {
                            Text("Doesn't count").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let stats = entry.stats {
                        Text("\(stats.points) PTS · \(stats.rebounds) REB · \(stats.assists) AST · \(stats.steals) STL · \(stats.blocks) BLK · \(stats.turnovers) TO")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(entry.status == .scheduled ? "Tips off \(entry.tipOff.formatted(date: .abbreviated, time: .shortened))" : "In progress")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Tournament Games")
        } footer: {
            if !entries.isEmpty {
                Text("Fantasy points use this league's scoring, including the seed multiplier.")
            }
        }
    }
}

#Preview("Game log") {
    Form {
        GameLogSection(entries: [
            GameLogEntry(gameID: UUID(), round: .roundOf64, tipOff: Date(), status: .final,
                         opponent: SchoolResponse(id: UUID(), name: "Harbor City Tech", seed: 14, region: "East", isEliminated: true),
                         stats: StatLine(points: 22, rebounds: 7, assists: 3, steals: 1, blocks: 0, turnovers: 2),
                         fantasyPoints: Decimal(string: "31.5")),
            GameLogEntry(gameID: UUID(), round: .roundOf32, tipOff: Date().addingTimeInterval(86_400), status: .scheduled,
                         opponent: SchoolResponse(id: UUID(), name: "Cedar Ridge State", seed: 6, region: "East", isEliminated: false),
                         stats: nil, fantasyPoints: nil),
        ])
    }
}
