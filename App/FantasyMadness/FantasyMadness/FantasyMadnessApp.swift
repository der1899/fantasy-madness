import SwiftUI

@main
struct FantasyMadnessApp: App {
    @State private var session = Self.makeSession()
    @AppStorage(AppTheme.storageKey) private var theme = AppTheme.hardwood

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(\.appTheme, theme)
                .tint(theme.accent)
                // Check a saved login once at launch.
                .task { await session.restore() }
        }
    }

    /// UI tests launch with `-uiTestingInMemoryLogin` so their sign-in lives
    /// only in memory and never replaces the login saved in the Keychain. They
    /// pick a server with `-serverURL <address>`, which UserDefaults applies
    /// for that launch only.
    private static func makeSession() -> Session {
        LaunchOptions.isUITesting ? Session(tokens: InMemoryTokenStore()) : Session()
    }
}

/// How the app was launched.
enum LaunchOptions {
    /// Launched by the UI tests (`-uiTestingInMemoryLogin`). Debug builds only.
    static let isUITesting: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-uiTestingInMemoryLogin")
        #else
        false
        #endif
    }()
}
