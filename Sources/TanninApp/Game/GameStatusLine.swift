import SwiftUI
import TanninCore

struct GameStatusLine: View {
    @Environment(AppModel.self) private var model
    let game: LibraryGame

    var body: some View {
        let action = model.action(for: game)
        HStack(spacing: 6) {
            symbol(action).image
            Text(action.status).fontWeight(.medium)
            if let size = game.sizeOnDisk, size > 0, action == .play {
                Text("· \(size.formatted(.byteCount(style: .file)))").foregroundStyle(.secondary)
            }
        }
        .lineLimit(2)
        .accessibilityElement(children: .combine)
    }

    private func symbol(_ action: GameAction) -> StatusSymbol {
        switch action {
        case .running, .play: .ok
        case .install, .installing: .download
        case .retry, .openSteam, .blocked: .warning
        case .saveAndPlay: .info
        default: .pending
        }
    }
}
