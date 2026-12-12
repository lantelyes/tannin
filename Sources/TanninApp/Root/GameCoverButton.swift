import SwiftUI
import TanninCore

struct GameCoverButton: View {
    @Environment(AppModel.self) private var model
    let game: LibraryGame
    var selected = false
    @State private var cover: CGImage?
    @State private var hovering = false

    var body: some View {
        Button {
            model.selection = .game(game.appID)
        } label: {
            Rectangle()
                .fill(LinearGradient(colors: [Color(red: 0.53, green: 0.16, blue: 0.25),
                                               Color(red: 0.13, green: 0.08, blue: 0.21)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    if let cover {
                        Image(decorative: cover, scale: 1).resizable().scaledToFill()
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "gamecontroller.fill").font(.largeTitle)
                            Text(game.name).font(.headline).lineLimit(7)
                                .minimumScaleFactor(0.8).multilineTextAlignment(.center)
                        }
                        .foregroundStyle(.white).padding(12)
                    }
                }
                .clipShape(.rect(cornerRadius: 13))
                .shadow(color: .black.opacity(0.13), radius: 3, y: 2)
                .overlay {
                    RoundedRectangle(cornerRadius: 17)
                        .strokeBorder(Color.duskAccent, lineWidth: selected ? 3 : 2)
                        .padding(-5).opacity(selected ? 1 : (hovering ? 0.6 : 0))
                }
                .contentShape(.rect(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(game.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(game.name)
        .task(id: game.art.cover) {
            cover = nil
            guard let url = game.art.cover else { return }
            let loaded = await ArtworkCache.image(at: url, pixels: 640)
            if !Task.isCancelled { cover = loaded }
        }
    }
}
