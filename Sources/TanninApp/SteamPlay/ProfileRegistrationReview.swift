import SwiftUI
import TanninCore

/// Shared Steam registration can be due even when every game's individual profile is current.
struct ProfileRegistrationReview: View {
    @Environment(AppModel.self) private var model
    @Environment(Updates.self) private var updates
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 13) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Finish updating Steam Play")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Tannin \(updates.currentVersion) is installed.")
                        .foregroundStyle(.secondary)
                }
            }

            Text("Register the game profiles included in this update so Steam can use them when Tannin is closed.")
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 12) {
                detail("checkmark", "Your settings stay the same",
                       "Your games keep their Wine versions, renderers and launch options.")
                Divider()
                detail("arrow.clockwise", "Steam will restart if it’s open",
                       "Quit any open games before you continue.")
            }
            .padding(16)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 15))
            Text("You can also register profiles later in Activity.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Later", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Register Profiles") {
                    dismiss()
                    Task { await model.runUpkeep(.gameProfiles) }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(Color.duskControl)
                .disabled(model.isBusy || model.upkeep.first != .gameProfiles)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 485)
    }

    private func detail(_ symbol: String, _ title: String, _ explanation: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Color.duskAccent)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                Text(explanation).font(.callout).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
