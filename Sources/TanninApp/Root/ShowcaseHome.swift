import SwiftUI
import TanninCore

struct ShowcaseHome: View {
    @Environment(AppModel.self) private var model
    let game: LibraryGame
    @State private var shelf: [LibraryGame] = []

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let pad = min(62, max(27, width * 0.035))
            let gap = min(31, max(15, width * 0.018))
            let count: CGFloat = max(4, min(10, (width / 177).rounded(.down)))
            let proposed = (width - 2 * pad - (count - 1) * gap) / count
            let tileWidth = min(proposed, (geo.size.height * 0.37) / 1.5)
            VStack(spacing: 0) {
                GameHero(game: game, horizontalInset: pad, browse: browse)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                covers(tileWidth: tileWidth, gap: gap, pad: pad)
            }
        }
        .onChange(of: model.library, initial: true) { rebuild() }
        .onChange(of: game.id) { if !shelf.contains(where: { $0.id == game.id }) { rebuild() } }
        .onMoveCommand { direction in
            if direction == .right { move(1) }
            if direction == .left { move(-1) }
        }
    }

    private var browse: ((Int) -> Void)? {
        guard shelf.count > 1 else { return nil }
        return { delta in move(delta) }
    }

    private func covers(tileWidth: CGFloat, gap: CGFloat, pad: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text((shelf.first?.minutesPlayed ?? 0) > 0 ? "Most Played" : "Your Games")
                    .font(.system(size: 23, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    model.search = ""
                    model.selection = .library
                } label: {
                    HStack(spacing: 6) {
                        Text("All Games")
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }
                    .foregroundStyle(.secondary)
                }.buttonStyle(.plain)
            }
            .padding(.horizontal, pad)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    // Include the selection stroke in the scroll target, so revealing
                    // a game at either edge never clips the outside of the ring.
                    let inset: CGFloat = 6
                    LazyHStack(spacing: gap - 2 * inset) {
                        ForEach(shelf) { item in
                            GameCoverButton(game: item, selected: item.id == game.id)
                                .frame(width: tileWidth, height: tileWidth * 1.5)
                                .padding(.leading, item.id == shelf.first?.id ? pad : inset)
                                .padding(.trailing, item.id == shelf.last?.id ? pad : inset)
                                .id(item.id)
                        }
                    }
                    .padding(.vertical, 7)
                }
                .scrollIndicators(.hidden)
                .frame(height: tileWidth * 1.5 + 14)
                .onChange(of: game.id, initial: true) { proxy.scrollTo(game.id) }
                .onChange(of: shelf.map(\.id)) { proxy.scrollTo(game.id) }
            }
        }
        .padding(.top, 23).padding(.bottom, 25)
    }

    private func rebuild() {
        shelf = model.library.shelf(including: game.id)
    }

    private func move(_ offset: Int) {
        guard let index = shelf.firstIndex(where: { $0.id == game.id }), shelf.count > 1 else { return }
        model.selection = .game(shelf[(index + shelf.count + offset) % shelf.count].id)
    }
}
