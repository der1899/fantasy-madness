import FantasyCore
import SwiftUI

/// Waivers, league settings, testing tools, and account settings.
struct MoreView: View {
    let league: LeagueResponse
    @Environment(Session.self) private var session
    @State private var showingServerSettings = false
    @State private var confirmingSignOut = false
    @Environment(\.appTheme) private var theme

    var body: some View {
        NavigationStack {
            List {
                Section(league.name) {
                    if league.status == .active || league.status == .complete {
                        NavigationLink("Waivers") { WaiversScreen(league: league) }
                    }
                    NavigationLink {
                        LeagueSettingsView(league: league)
                    } label: {
                        LabeledContent("League Settings", value: league.settings.summary)
                    }
                    if let team = league.teams.first(where: { $0.ownerUserID != nil && $0.ownerUserID == session.user?.id }) {
                        LabeledContent("Your team", value: team.name)
                    }
                }
                Section("Testing") {
                    NavigationLink("Simulation") { SimulationView() }
                }
                Section("Account") {
                    LabeledContent("Username", value: session.user?.username ?? "")
                    Button("Sign Out", role: .destructive) { confirmingSignOut = true }
                        .confirmationDialog("Sign out of Fantasy Madness?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
                            Button("Sign Out", role: .destructive) { session.signOut() }
                        }
                }
                Section("App") {
                    NavigationLink {
                        AppearanceView()
                    } label: {
                        LabeledContent("Appearance", value: theme.label)
                    }
                    Button {
                        showingServerSettings = true
                    } label: {
                        LabeledContent("Server", value: session.serverURL.absoluteString)
                    }
                    .foregroundStyle(.primary)
                }
            }
            .themedBackground()
            .navigationTitle("More")
            .toolbar { LeagueSwitcher() }
            .sheet(isPresented: $showingServerSettings) {
                NavigationStack { ServerSettingsView() }
            }
        }
    }
}

#Preview {
    MoreView(league: SampleData.league)
        .environment(Session.preview())
        .environment(LeagueStore.preview())
        .environment(LiveConnection(session: .preview()))
}
