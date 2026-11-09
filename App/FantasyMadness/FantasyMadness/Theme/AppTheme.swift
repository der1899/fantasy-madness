import SwiftUI
import UIKit

/// The app's look, picked in More › Appearance. Hardwood is the basketball
/// court look; Classic is the original system look, kept unchanged.
enum AppTheme: String, CaseIterable, Identifiable {
    case hardwood
    case classic

    var id: Self { self }

    /// The UserDefaults key for the chosen theme.
    static let storageKey = "appTheme"

    var label: String {
        switch self {
        case .hardwood: "Hardwood"
        case .classic: "Classic"
        }
    }

    /// The tint for buttons, toggles, and selections. `nil` keeps the system accent.
    var accent: Color? {
        switch self {
        case .hardwood: .basketballOrange
        case .classic: nil
        }
    }

    /// Marks the user's own things: their team in lists, their turn to pick.
    var highlight: Color {
        switch self {
        case .hardwood: .hokieMaroon
        case .classic: .accentColor
        }
    }
}

extension EnvironmentValues {
    @Entry var appTheme: AppTheme = .hardwood
}

extension Color {
    /// Basketball orange: the Hardwood accent.
    static let basketballOrange = Color(light: 0xC2531A, dark: 0xF08A3E)
    /// Virginia Tech maroon: Hardwood's second accent, used sparingly.
    static let hokieMaroon = Color(light: 0x861F41, dark: 0xD7668A)

    /// A color that changes with light and dark mode, from hex RGB values.
    nonisolated init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    nonisolated init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }
}

private extension UIColor {
    nonisolated convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

extension View {
    /// Puts the Hardwood floor behind a list or form. Classic leaves the
    /// system background.
    func themedBackground() -> some View {
        modifier(ThemedBackground())
    }
}

private struct ThemedBackground: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        // One view tree for both themes, so switching keeps scroll position.
        content
            .scrollContentBackground(theme == .hardwood ? .hidden : .automatic)
            .background {
                if theme == .hardwood {
                    HardwoodFloor().ignoresSafeArea()
                }
            }
    }
}
