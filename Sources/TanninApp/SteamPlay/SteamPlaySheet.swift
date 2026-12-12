import SwiftUI

struct SteamPlaySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// First-run errors appear in the setup window instead of the main window.
    var isForSetup = false

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Text("Enable Steam Play?")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            SteamPlayCard()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Enable & Restart Steam") {
                    dismiss()
                    Task {
                        if isForSetup {
                            await model.addSteamPlayFromSetup()
                        } else {
                            await model.addSteamPlay()
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.duskControl)
                .keyboardShortcut(.defaultAction)
                .disabled(model.isBusy)
            }
            .controlSize(.large)
        }
        .padding(23)
        .frame(width: 496)
    }
}
