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
                LeagueTabView()
            }
        }
        .sheet(isPresented: $showingServerSettings) {
            NavigationStack { ServerSettingsView() }
        }
    }
}

#Preview("Signed in") {
    RootView().environment(Session.preview())
}

#Preview("Signed out") {
    RootView().environment(Session.preview(.signedOut))
}

#Preview("Server down") {
    RootView().environment(Session.preview(.restoreFailed(message: "Can't reach the server at http://localhost:8080.")))
}
