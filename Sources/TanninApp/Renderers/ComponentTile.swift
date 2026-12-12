import SwiftUI

/// Native symbols stay distinguishable when Increase Contrast or Differentiate Without Color is on.
struct ComponentTile: View {
    enum Kind {
        case engine, renderer

        var systemImage: String {
            switch self {
            case .engine: "shippingbox"
            case .renderer: "square.3.layers.3d"
            }
        }
    }

    let kind: Kind
    var isOnThisMac = true
    var size = 26.0

    var body: some View {
        Image(systemName: kind.systemImage)
            .font(.system(size: size * 0.66, weight: .regular))
            .foregroundStyle(isOnThisMac ? Color.duskAccent : .secondary)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
