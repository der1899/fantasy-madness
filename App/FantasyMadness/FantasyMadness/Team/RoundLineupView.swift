import FantasyCore
import SwiftUI

/// A team's lineup for one round: where each player sat when his game
/// tipped off, and what he scored (RULES.md §5.4).
struct RoundLineupView: View {
    let round: TeamRoundResponse

    var body: some View {
        List {
            section("Starters", players: round.players.filter(\.isStarter), points: round.starterPoints)
            section("Bench", players: round.players.filter { !$0.isStarter }, points: round.benchPoints)
        }
        .themedBackground()
        .navigationTitle(round.round.label)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: String, players: [RoundLineupPlayer], points: Decimal) -> some View {
        Section {
            if players.isEmpty {
                Text(title == "Starters" ? "Nobody started a game this round." : "Nobody on the bench played this round.")
                    .foregroundStyle(.secondary)
            }
            ForEach(players, id: \.player.id) { player in
                NavigationLink(value: PlayerSelection(id: player.player.id, name: player.player.name)) {
                    RoundLineupRow(player: player)
                }
            }
        } header: {
            HStack {
                Text(title)
                Spacer()
                Text(points.formatted(.number.precision(.fractionLength(1))))
                    .monospacedDigit()
            }
        } footer: {
            if title == "Bench" {
                Text("Each player's spot is where he sat when his game tipped off. Only starters score; bench points break ties.")
            }
        }
    }
}

struct RoundLineupRow: View {
    let player: RoundLineupPlayer

    var body: some View {
        HStack(spacing: 12) {
            PositionBadge(position: player.position)
            VStack(alignment: .leading, spacing: 2) {
                Text(player.player.name).foregroundStyle(.primary)
                Text("\(player.school.name) · \(player.school.seed) seed\(player.isOnRoster ? "" : " · dropped since")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let points = player.points {
                Text(points.formatted(.number.precision(.fractionLength(1))))
                    .font(.subheadline.monospacedDigit())
            } else {
                Text("No stats yet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        RoundLineupView(round: SampleData.rounds(for: SampleData.team(id: UUID()))[1])
    }
}
