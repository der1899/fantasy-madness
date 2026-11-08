import SwiftUI

/// Shows sign-in or the app, depending on the session.
struct RootView: View {
    @Environment(Session.self) private var session
    @State private var showingServerSettings = false

    var body: some View {
        Group {
            switch session.state {
            case .restoring:
                ProgressView("Signing in…")
            case .restoreFailed(let message):
                ContentUnavailableView {
                    Label("Couldn't Sign In", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await session.restore() } }
                        .buttonStyle(.glassProminent)
                    Button("Server Address") { showingServerSettings = true }
                    Button("Sign Out", role: .destructive) { session.signOut() }
                }
            case .signedOut:
                AuthView()
            case .signedIn:
                SignedInView()
            }
        }
        .sheet(isPresented: $showingServerSettings) {
            NavigationStack { ServerSettingsView() }
        }
    }
}

/// Holds the signed-in user's leagues. Made fresh at each sign-in, so one
/// account never sees another's leagues.
struct SignedInView: View {
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var leagues: LeagueStore?
    @State private var live: LiveConnection?

    var body: some View {
        if let leagues, let live {
            LeagueTabView()
                .environment(leagues)
                .environment(live)
                // No live connection in the background; reconnecting resyncs.
                .onChange(of: scenePhase) {
                    switch scenePhase {
                    case .background: live.pause()
                    case .active: live.resume()
                    default: break
                    }
                }
        } else {
            Color.clear.onAppear {
                // UI tests remember their league selection separately from the user's.
                leagues = LeagueStore(session: session,
                                      defaults: LaunchOptions.isUITesting ? UserDefaults(suiteName: "ui-testing") ?? .standard : .standard)
                live = LiveConnection(session: session)
            }
        }
    }
}

#Preview("Signed out") {
    RootView().environment(Session.preview(.signedOut))
}

#Preview("Server down") {
    RootView().environment(Session.preview(.restoreFailed(message: "Can't reach the server at http://localhost:8080.")))
}
