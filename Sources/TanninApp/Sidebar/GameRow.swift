import SwiftUI
import TanninCore

struct GameRow: View {
    @Environment(AppModel.self) private var model
    let game: LibraryGame

    private var subtitle: String? {
        let action = model.action(for: game)
        switch action {
        case .play, .blocked, .checking, .install: return nil
        case .setup: return model.profileSubtitle(game.appID)
        default: return action.status
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text(game.name).lineLimit(1)
                    if let note = subtitle {
                        Text(note).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            } icon: {
                GameThumbnail(url: game.art.thumbnail)
            }
            if !game.isInstalled {
                Spacer(minLength: 0)
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Not installed")
            }
        }
    }
}
