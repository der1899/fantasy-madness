import FantasyCore
import SwiftUI

/// Account and app settings. Waivers, league settings, and simulation
/// controls join this list in later slices.
struct MoreView: View {
    @Environment(Session.self) private var session
    @State private var showingServerSettings = false
    @State private var confirmingSignOut = false

    var body: some View {
        NavigationStack {
            List {
                Section("Account") {
                    LabeledContent("Username", value: session.user?.username ?? "")
                    Button("Sign Out", role: .destructive) { confirmingSignOut = true }
                        .confirmationDialog("Sign out of Fantasy Madness?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
                            Button("Sign Out", role: .destructive) { session.signOut() }
                        }
                }
                Section("App") {
                    Button {
                        showingServerSettings = true
                    } label: {
                        LabeledContent("Server", value: session.serverURL.absoluteString)
                    }
                    .foregroundStyle(.primary)
                }
            }
            .navigationTitle("More")
            .sheet(isPresented: $showingServerSettings) {
                NavigationStack { ServerSettingsView() }
            }
        }
    }
}

#Preview {
    MoreView().environment(Session.preview())
}
