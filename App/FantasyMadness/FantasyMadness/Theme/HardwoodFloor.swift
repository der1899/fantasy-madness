import SwiftUI

/// Maple floorboards like a basketball court: long boards with staggered
/// joints and slightly different tones. Dark mode uses a darker stain.
struct HardwoodFloor: View {
    @Environment(\.colorScheme) private var colorScheme

    private static let lightTones: [Color] = [0xEED8B4, 0xEAD2AA, 0xF1DDBB, 0xE8CFA5].map(Color.init(hex:))
    private static let darkTones: [Color] = [0x3B2B1F, 0x3F2E21, 0x37281B, 0x42301F].map(Color.init(hex:))
    private static let boardWidth: CGFloat = 26
    private static let boardLength: CGFloat = 220

    var body: some View {
        Canvas { context, size in
            let tones = colorScheme == .dark ? Self.darkTones : Self.lightTones
            let seam = colorScheme == .dark ? Color.black.opacity(0.35) : Color(hex: 0x8C6233).opacity(0.18)
            var column = 0
            var x: CGFloat = 0
            while x < size.width {
                // Offset each board's joints so they don't line up across the floor.
                var y = -CGFloat((column * 83) % Int(Self.boardLength))
                var piece = 0
                while y < size.height {
                    let board = CGRect(x: x, y: y, width: Self.boardWidth, height: Self.boardLength)
                    context.fill(Path(board), with: .color(tones[(column * 3 + piece * 2) % tones.count]))
                    context.fill(Path(CGRect(x: x, y: y, width: Self.boardWidth, height: 1)), with: .color(seam))
                    y += Self.boardLength
                    piece += 1
                }
                context.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(seam))
                x += Self.boardWidth
                column += 1
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview("Light") {
    HardwoodFloor().ignoresSafeArea()
}

#Preview("Dark") {
    HardwoodFloor().ignoresSafeArea().preferredColorScheme(.dark)
}
