import SwiftUI
import TanninCore

/// A shortcut from other pages to the outstanding Steam Play tasks.
struct UpkeepSidebarRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if SteamPlayHealth.showsUpdateShortcut(pending: !model.upkeep.isEmpty, busy: model.isBusy,
                                               onSteamPlayPage: model.selection == .steamPlay) {
            Button {
                model.selection = .steamPlay
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Update Steam Play")
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 9)
                .frame(minHeight: 42)
                .background(.quaternary, in: .rect(cornerRadius: 8))
                .contentShape(.rect(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
            .help("Open Steam Play to review updates")
        }
    }

    private var symbol: String {
        switch model.upkeep.first {
        case .gameProfiles: "checklist"
        case .graphicsLayers: "display"
        case .steamPlay: model.upkeepDownloadBytes > 0 ? "arrow.down.circle" : "arrow.triangle.2.circlepath"
        case nil: "wrench.and.screwdriver"
        }
    }

    private var summary: String {
        model.upkeep.map { item in
            switch item {
            case .steamPlay: "Wine and Steam bridge"
            case .graphicsLayers: "Renderers"
            case .gameProfiles: "Game profiles"
            }
        }.joined(separator: ", ")
    }
}
