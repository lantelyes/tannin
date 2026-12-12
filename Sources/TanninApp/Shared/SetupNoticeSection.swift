import SwiftUI

/// The same notice appears in a Form and in a plain ScrollView. Keep the label layout explicit.
struct SetupNoticeSection: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Section {
            HStack(spacing: 10) {
                StatusSymbol.pending.image
                VStack(alignment: .leading, spacing: 2) {
                    Text("Setup isn’t finished").fontWeight(.medium)
                    Text("Tannin still needs to download a few things.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Continue Setup…") { openWindow(id: WindowID.setup) }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.duskControl)
                    .fixedSize()
            }
        }
    }
}
