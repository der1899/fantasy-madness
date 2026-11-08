import SwiftUI

@main
struct FantasyMadnessApp: App {
    @State private var session = Session()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                // Check a saved login once at launch.
                .task { await session.restore() }
        }
    }
}
