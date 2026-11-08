import FantasyCore
import SwiftUI

/// The toolbar menu every league tab shares: switch leagues, or create or
/// join another.
struct LeagueSwitcher: ToolbarContent {
    @Environment(LeagueStore.self) private var leagues

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            @Bindable var leagues = leagues
            Menu {
                Picker("League", selection: $leagues.selectedID) {
                    ForEach(leagues.leagues, id: \.id) { league in
                        Text(league.name).tag(Optional(league.id))
                    }
                }
                Divider()
                Button("Create League", systemImage: "plus") { leagues.sheet = .create }
                Button("Join with Code", systemImage: "ticket") { leagues.sheet = .join }
            } label: {
                // Text, not a Label: toolbars show a Label as its icon only.
                HStack(spacing: 4) {
                    Text(leagues.selected?.name ?? "Leagues")
                        .font(.headline)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .accessibilityLabel("League: \(leagues.selected?.name ?? "none"). Switch league")
            }
            .accessibilityIdentifier("leagueSwitcher")
        }
    }
}

/// Shown when the user isn't in any league yet.
struct NoLeaguesView: View {
    @Environment(LeagueStore.self) private var leagues

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("No Leagues Yet", systemImage: "basketball")
            } description: {
                Text("Create a league and invite friends (or fill it with CPU teams), or join one with an invite code.")
            } actions: {
                Button("Create League") { leagues.sheet = .create }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("createLeagueStart")
                Button("Join with Code") { leagues.sheet = .join }
                    .buttonStyle(.glass)
            }
            .navigationTitle("Fantasy Madness")
        }
    }
}

#Preview("No leagues") {
    NoLeaguesView().environment(LeagueStore.preview([]))
}
