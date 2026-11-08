import FantasyCore
import SwiftUI

/// The signed-in app: tabs scoped to the selected league
/// (docs/System_Architecture.md §3, navigation). With no leagues yet, a
/// welcome screen offers create and join instead.
struct LeagueTabView: View {
    enum TabID: Hashable {
        case team, players, draft, bracket, more
    }

    @Environment(LeagueStore.self) private var leagues
    @State private var selection = TabID.team

    var body: some View {
        @Bindable var leagues = leagues
        Group {
            if !leagues.hasLoaded {
                ProgressView("Loading leagues…")
            } else if let error = leagues.loadError, leagues.leagues.isEmpty {
                ContentUnavailableView {
                    Label("Couldn't Load Leagues", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { Task { await leagues.load() } }
                        .buttonStyle(.glassProminent)
                }
            } else if let league = leagues.selected {
                tabs(for: league)
            } else {
                NoLeaguesView()
            }
        }
        .task { await leagues.load() }
        .sheet(item: $leagues.sheet) { sheet in
            NavigationStack {
                switch sheet {
                case .create: CreateLeagueView()
                case .join: JoinLeagueView()
                }
            }
        }
    }

    private func tabs(for league: LeagueResponse) -> some View {
        TabView(selection: $selection) {
            Tab("My Team", systemImage: "person.crop.square", value: .team) {
                LeagueTab(title: "My Team") {
                    ComingSoonView(systemImage: "person.crop.square", description: "Your lineup and bench, once the draft is done.")
                }
            }
            Tab("Players", systemImage: "person.3", value: .players) {
                LeagueTab(title: "Players") {
                    ComingSoonView(systemImage: "person.3", description: "Search players, see projections, and pick up free agents.")
                }
            }
            Tab(draftTabTitle(league), systemImage: league.status == .setup || league.status == .drafting ? "list.number" : "chart.bar",
                value: .draft) {
                LeagueTab(title: draftTabTitle(league)) {
                    switch league.status {
                    case .setup:
                        LeagueSetupView(league: league)
                    case .drafting:
                        DraftRoomScreen(league: league)
                    case .active, .complete:
                        ComingSoonView(systemImage: "chart.bar", description: "League standings with live scores.")
                    }
                }
            }
            Tab("Bracket", systemImage: "trophy", value: .bracket) {
                LeagueTab(title: "Bracket") {
                    ComingSoonView(systemImage: "trophy", description: "The tournament bracket with live scores.")
                }
            }
            Tab("More", systemImage: "ellipsis", value: .more) {
                MoreView(league: league)
            }
        }
        // Each league starts on its own team.
        .id(league.id)
    }

    private func draftTabTitle(_ league: LeagueResponse) -> String {
        league.status == .setup || league.status == .drafting ? "Draft" : "Standings"
    }
}

/// One league tab: its own navigation stack with the league switcher.
struct LeagueTab<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .toolbar { LeagueSwitcher() }
        }
    }
}

/// A league tab whose screen arrives in a later slice.
struct ComingSoonView: View {
    let systemImage: String
    let description: String

    var body: some View {
        ContentUnavailableView("Coming Soon", systemImage: systemImage, description: Text(description))
    }
}

#Preview("League in setup") {
    LeagueTabView()
        .environment(Session.preview())
        .environment(LeagueStore.preview())
        .environment(LiveConnection(session: .preview()))
}

#Preview("No leagues") {
    LeagueTabView()
        .environment(Session.preview())
        .environment(LeagueStore.preview([]))
        .environment(LiveConnection(session: .preview()))
}
