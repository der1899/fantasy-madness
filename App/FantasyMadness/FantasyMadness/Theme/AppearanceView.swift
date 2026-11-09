import FantasyCore
import SwiftUI

/// Pick the app's theme and bracket layout. Saved on this device.
struct AppearanceView: View {
    @AppStorage(AppTheme.storageKey) private var theme = AppTheme.hardwood
    @AppStorage(BracketLayout.storageKey) private var bracketLayout = BracketLayout.swipe

    var body: some View {
        List {
            Section {
                Picker("Theme", selection: $theme) {
                    ForEach(AppTheme.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Theme")
            } footer: {
                Text("Hardwood is the basketball court look. Classic is the original system look.")
            }
            Section {
                Picker("Bracket", selection: $bracketLayout) {
                    ForEach(BracketLayout.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Bracket")
            } footer: {
                Text("Classic is the original bracket list, with a menu to pick the round.")
            }
            Section("Position Badges") {
                HStack {
                    ForEach([Position.pointGuard, .shootingGuard, .smallForward, .powerForward, .center], id: \.self) {
                        PositionBadge(position: $0)
                    }
                }
            }
        }
        .navigationTitle("Appearance")
        .themedBackground()
    }
}

#Preview {
    NavigationStack { AppearanceView() }
}
