import SwiftUI

extension Color {
    static let duskAccent = dusk(light: 0xB31C41, dark: 0xFF958E)
    // White labels need a stronger fill than the coral used for text on dark backgrounds.
    static let duskControl = dusk(light: 0xB31C41, dark: 0xBF2D4B)
    static let duskBackground = dusk(light: 0xFCF9F8, dark: 0x19161B)
    static let duskSurface = dusk(light: 0xFFFFFF, dark: 0x302B32)

    private static func dusk(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}
