import SwiftUI
import TanninCore

/// Preserve the full Steam cover or landscape banner in the game sheet header.
struct GameThumbnail: View {
    let art: GameArt
    @Environment(\.displayScale) private var displayScale
    @State private var image: CGImage?

    private struct Request: Hashable {
        let art: GameArt
        let pixels: Int
    }

    private var size: CGSize {
        if art.cover != nil { return CGSize(width: 36, height: 54) }
        if art.banner != nil { return CGSize(width: 78, height: 54) }
        return CGSize(width: 54, height: 54)
    }

    var body: some View {
        let request = Request(art: art, pixels: Int(ceil(max(size.width, size.height) * displayScale)))
        ZStack {
            if let image {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 6))
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
        .task(id: request) {
            image = nil
            for url in [request.art.cover, request.art.header, request.art.hero].compactMap({ $0 }) {
                guard !Task.isCancelled else { return }
                if let loaded = await ArtworkCache.image(at: url, pixels: request.pixels) {
                    if !Task.isCancelled { image = loaded }
                    return
                }
            }
        }
    }
}
