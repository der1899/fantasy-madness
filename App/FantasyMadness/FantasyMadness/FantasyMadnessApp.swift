import SwiftUI

@main
struct FantasyMadnessApp: App {
    @State private var session = Self.makeSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                // Check a saved login once at launch.
                .task { await session.restore() }
        }
    }

    /// UI tests launch with `-uiTestingInMemoryLogin` so their sign-in lives
    /// only in memory and never replaces the login saved in the Keychain. They
    /// pick a server with `-serverURL <address>`, which UserDefaults applies
    /// for that launch only.
    private static func makeSession() -> Session {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTestingInMemoryLogin") {
            return Session(tokens: InMemoryTokenStore())
        }
        #endif
        return Session()
    }
}
