import SwiftUI

/// Display the same consent information on the first-run screen and in the Manage sheet.
struct SteamPlayCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            point("shippingbox", "Changes to Steam",
                  "Tannin adds one file and replaces Valve’s signature with a local one. Valve doesn’t support this change.")
            Divider()
            point("arrow.clockwise", "Steam will restart",
                  "Allow Tannin in App Management if macOS asks. Steam may request Accessibility and Input Monitoring again.")
            Divider()
            point("arrow.uturn.backward", "You can undo this",
                  "Remove Steam Play in Manage to restore a Valve-signed copy. Your games and saves stay in place.")
        }
        .padding(16)
        .background(Color.duskSurface.opacity(0.8), in: .rect(cornerRadius: 16))
    }

    private func point(_ symbol: String, _ title: String, _ description: String) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Color.duskAccent)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(description).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}
