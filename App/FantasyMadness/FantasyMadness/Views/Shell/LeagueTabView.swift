import SwiftUI

/// The signed-in app: tabs scoped to the selected league
/// (docs/System_Architecture.md §3, pages).
///
/// Leagues arrive in slice 5b; until then each league tab explains what
/// it will show.
struct LeagueTabView: View {
    enum TabID: Hashable {
        case team, players, draft, bracket, more
    }

    @State private var selection = TabID.team

    var body: some View {
        TabView(selection: $selection) {
            Tab("My Team", systemImage: "person.crop.square", value: .team) {
                LeaguePlaceholderView(title: "My Team", systemImage: "person.crop.square",
                                      description: "Your lineup and bench, once you've joined a league and drafted.")
            }
            Tab("Players", systemImage: "person.3", value: .players) {
                LeaguePlaceholderView(title: "Players", systemImage: "person.3",
                                      description: "Search players, see projections, and pick up free agents.")
            }
            Tab("Draft", systemImage: "list.number", value: .draft) {
                LeaguePlaceholderView(title: "Draft", systemImage: "list.number",
                                      description: "The live draft room, then league standings once the draft is done.")
            }
            Tab("Bracket", systemImage: "trophy", value: .bracket) {
                LeaguePlaceholderView(title: "Bracket", systemImage: "trophy",
                                      description: "The tournament bracket with live scores.")
            }
            Tab("More", systemImage: "ellipsis", value: .more) {
                MoreView()
            }
        }
    }
}

/// A league tab with nothing to show yet.
struct LeaguePlaceholderView: View {
    let title: String
    let systemImage: String
    let description: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: systemImage, description: Text(description))
                .navigationTitle(title)
        }
    }
}

#Preview {
    LeagueTabView().environment(Session.preview())
}
