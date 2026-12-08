import SwiftUI

/// A game's cover, cropped to its place in the sidebar or the game header.
struct GameThumbnail: View {
    let url: URL?
    var size = CGSize(width: 20, height: 20)
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: 5))
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            image = await ArtworkCache.image(at: url, pixels: 96)
        }
    }
}
