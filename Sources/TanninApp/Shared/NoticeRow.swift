import SwiftUI

/// Grouped forms provide their own row background. Only standalone notices need a tint.
struct NoticeRow<Actions: View>: View {
    let symbol: StatusSymbol
    let text: String
    var standalone = false
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            symbol.image
            // No fixed vertical size here: when the window works out its smallest size it offers almost no width,
            // and text that insists on its full height at that width makes the window grow to the screen.
            Text(text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            // The text is laid out first and takes all the width it is offered, so the buttons have to
            // insist on their own size or they are squeezed to slivers.
            HStack(spacing: 8) { actions }
                .fixedSize()
        }
        .padding(.horizontal, standalone ? 12 : 0)
        .padding(.vertical, standalone ? 9 : 2)
        .background {
            if standalone {
                RoundedRectangle(cornerRadius: 10).fill(symbol.color.opacity(0.14))
            }
        }
        .accessibilityElement(children: .contain)
    }
}

extension NoticeRow where Actions == EmptyView {
    init(symbol: StatusSymbol, text: String, standalone: Bool = false) {
        self.init(symbol: symbol, text: text, standalone: standalone) { EmptyView() }
    }
}
