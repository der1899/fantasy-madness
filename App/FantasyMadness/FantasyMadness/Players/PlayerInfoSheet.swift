import FantasyCore
import SwiftUI

/// Everything the app shows about a player at a glance: position, school,
/// season averages, and projections under the league's settings.
struct PlayerSummaryDetails: View {
    let player: PlayerSummary

    var body: some View {
        Section {
            LabeledContent("Position") {
                PositionBadge(position: player.position)
            }
            LabeledContent("School", value: player.school.name)
            LabeledContent("Seed", value: "\(player.school.seed) (\(player.school.region))")
            if player.school.isEliminated {
                Label("Eliminated", systemImage: "xmark.circle").foregroundStyle(.red)
            }
        }
        Section("Season Averages") {
            let averages = player.seasonAverages
            Grid(horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    stat("PTS", averages.points)
                    stat("REB", averages.rebounds)
                    stat("AST", averages.assists)
                }
                GridRow {
                    stat("STL", averages.steals)
                    stat("BLK", averages.blocks)
                    stat("TO", averages.turnovers)
                }
            }
            .frame(maxWidth: .infinity)
        }
        Section {
            LabeledContent("Per game", value: player.projectedPointsPerGame.formatted(.number.precision(.fractionLength(1))))
            LabeledContent("Rest of tournament", value: player.projectedTournamentPoints.formatted(.number.precision(.fractionLength(1))))
        } header: {
            Text("Projected Fantasy Points")
        } footer: {
            Text("Under this league's scoring, including the seed multiplier and how far the school is expected to go.")
        }
    }

    private func stat(_ label: String, _ value: Decimal) -> some View {
        VStack(spacing: 2) {
            Text(value.formatted(.number.precision(.fractionLength(1))))
                .font(.headline.monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// A small popup with a player's details, loaded from the server.
struct PlayerInfoSheet: View {
    let leagueID: UUID
    let playerID: UUID
    /// Shown while loading.
    var name: String?

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var player: PlayerSummary?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if let player {
                    PlayerSummaryDetails(player: player)
                } else if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(player?.name ?? name ?? "Player")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            guard player == nil else { return }
            do throws(APIClientError) {
                player = try await session.api.send(.player(playerID, league: leagueID)).player
            } catch {
                session.handle(error)
                problem = error.message
            }
        }
    }
}

/// Which player's popup is open.
struct PlayerSelection: Identifiable, Hashable {
    let id: UUID
    let name: String?
}

#Preview("Details") {
    Form { PlayerSummaryDetails(player: SampleData.players[0]) }
}
