import FantasyCore
import SwiftUI

/// A player's or lineup spot's position as a capsule colored by position.
struct PositionBadge: View {
    let position: Position
    @ScaledMetric(relativeTo: .caption) private var minWidth = 32.0

    var body: some View {
        Text(position.rawValue)
            .font(.caption.weight(.bold))
            .foregroundStyle(position.badgeTextColor)
            .frame(minWidth: minWidth)
            .padding(.vertical, 4)
            .background(position.badgeColor, in: .capsule)
            .accessibilityLabel(position.name)
    }
}

/// A row of position buttons that filters a player list; All clears the filter.
struct PositionFilterBar: View {
    @Binding var selection: Position?
    let positions: [Position]

    var body: some View {
        HStack(spacing: 6) {
            chip(nil)
            ForEach(positions, id: \.self) { chip($0) }
        }
    }

    private func chip(_ position: Position?) -> some View {
        let isSelected = selection == position
        return Button {
            selection = position
        } label: {
            Text(position?.rawValue ?? "All")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(isSelected ? selectedText(position) : AnyShapeStyle(.primary))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(isSelected ? selectedFill(position) : AnyShapeStyle(.regularMaterial), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(position?.name ?? "All positions")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func selectedFill(_ position: Position?) -> AnyShapeStyle {
        if let position {
            AnyShapeStyle(position.badgeColor)
        } else {
            AnyShapeStyle(.tint)
        }
    }

    private func selectedText(_ position: Position?) -> AnyShapeStyle {
        if let position {
            AnyShapeStyle(position.badgeTextColor)
        } else {
            AnyShapeStyle(.white)
        }
    }
}

extension Position {
    /// Spoken and written-out name, e.g. "Point guard".
    var name: String {
        switch self {
        case .pointGuard: "Point guard"
        case .shootingGuard: "Shooting guard"
        case .smallForward: "Small forward"
        case .powerForward: "Power forward"
        case .center: "Center"
        case .guard: "Guard"
        case .forward: "Forward"
        }
    }

    /// Badge colors, the same in every theme. Simple lineups reuse the families: G is the
    /// PG orange, F the SF maroon.
    var badgeColor: Color {
        switch self {
        case .pointGuard, .guard: Color(light: 0xC2531A, dark: 0xC85A1C)
        case .shootingGuard: Color(hex: 0xF2A900)
        case .smallForward, .forward: Color(light: 0x861F41, dark: 0xA0294F)
        case .powerForward: Color(hex: 0x2E6B3A)
        case .center: Color(light: 0x1F3A68, dark: 0x2F5597)
        }
    }

    /// Text on `badgeColor`: black on amber, white on the darker colors.
    var badgeTextColor: Color {
        self == .shootingGuard ? .black : .white
    }
}

#Preview("Badges") {
    @Previewable @State var selection: Position? = .smallForward
    List {
        HStack {
            ForEach(Position.allCases, id: \.self) { PositionBadge(position: $0) }
        }
        HStack {
            ForEach(Position.allCases, id: \.self) { PositionBadge(position: $0) }
        }
        .environment(\.appTheme, .classic)
        PositionFilterBar(selection: $selection, positions: [.pointGuard, .shootingGuard, .smallForward, .powerForward, .center])
    }
    .themedBackground()
    .tint(AppTheme.hardwood.accent)
}
