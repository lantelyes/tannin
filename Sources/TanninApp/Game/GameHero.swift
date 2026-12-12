import SwiftUI
import TanninCore

struct GameHero: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let game: LibraryGame
    let horizontalInset: CGFloat
    let browse: ((Int) -> Void)?
    @State private var hero: CGImage?
    @State private var logo: CGImage?
    @State private var loadedArt: GameArt?

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            // Steam logos can contain substantial transparent padding. A short
            // banner leaves too little room for a legible mark under the toolbar.
            let compact = height < 310
            // Without artwork there is no subject to leave room for on the right.
            let plainTitle = loadedArt == game.art ? hero == nil && logo == nil
                : game.art.banner == nil && game.art.logo == nil
            ZStack(alignment: .bottomLeading) {
                artwork(compact: compact)
                VStack(alignment: .leading, spacing: height < 310 ? 12 : 20) {
                    title(compact: compact)
                        .frame(maxWidth: plainTitle ? .infinity : width * (compact ? 0.63 : 0.43),
                               maxHeight: max(51, height - (plainTitle || compact ? 188 : 207)),
                               alignment: .leading)
                    VStack(alignment: .leading, spacing: 13) {
                        GameHeroDetails(game: game)
                        HStack(spacing: 11) {
                            GameMainButton(game: game)
                            if game.isInstalled, model.action(for: game) != .saveAndPlay {
                                Button {
                                    model.gamePanel = .settings(game.id)
                                } label: {
                                    Label("Game Settings", systemImage: "slider.horizontal.3")
                                }
                                .buttonStyle(HeroButtonStyle())
                                .disabled(model.isBusy)
                            }
                            more
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, horizontalInset)
                .padding(.trailing, browse == nil ? horizontalInset : 155)
                .padding(.bottom, height < 310 ? 23 : 38)
                .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
            }
            .overlay(alignment: .bottomTrailing) {
                if let browse {
                    HStack(spacing: 9) {
                        arrow("Previous game", "chevron.left") { browse(-1) }
                        arrow("Next game", "chevron.right") { browse(1) }
                    }
                    .padding(.trailing, horizontalInset)
                    .padding(.bottom, height < 310 ? 23 : 38)
                }
            }
            .task(id: game.art) {
                let art = game.art
                let banner = if let url = art.banner { await ArtworkCache.image(at: url, pixels: 2600) } else { nil as CGImage? }
                let wordmark = if let url = art.logo { await ArtworkCache.image(at: url, pixels: 1100) } else { nil as CGImage? }
                guard !Task.isCancelled else { return }
                hero = banner
                logo = wordmark
                loadedArt = art
            }
        }
    }

    @ViewBuilder private func title(compact: Bool) -> some View {
        if !compact, let logo, loadedArt == game.art {
            Image(decorative: logo, scale: 1).resizable().scaledToFit()
                .shadow(color: .black.opacity(0.48), radius: 6, y: 2)
                .accessibilityElement().accessibilityLabel(game.name).accessibilityAddTraits(.isHeader)
        } else {
            Text(game.name).font(.system(size: compact ? 32 : 44, weight: .bold)).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.55), radius: 4, y: 1)
                .minimumScaleFactor(0.47).lineLimit(3).accessibilityAddTraits(.isHeader)
                .help(game.name)
        }
    }

    private func artwork(compact: Bool) -> some View {
        Rectangle()
            .fill(LinearGradient(colors: [Color(red: 0.23, green: 0.10, blue: 0.29),
                                          Color(red: 0.75, green: 0.16, blue: 0.27)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if let hero, loadedArt == game.art {
                    Image(decorative: hero, scale: 1).resizable().scaledToFill()
                }
            }
            .clipped()
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(reduceTransparency ? 0.8 : compact ? 0.63 : 0.34), location: 0),
                                       .init(color: .black.opacity(0.06), location: 0.57),
                                       .init(color: .clear, location: 0.92)],
                               startPoint: .leading, endPoint: .trailing)
                LinearGradient(stops: [.init(color: .black.opacity(0.19), location: 0),
                                       .init(color: .clear, location: 0.28),
                                       .init(color: .black.opacity(0.06), location: 0.5),
                                       .init(color: .black.opacity(0.68), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
    }

    private var more: some View {
        Menu {
            Button("Show in Steam") { model.showInSteam(game) }
            if !game.isInstalled {
                Button("Game Settings…") { model.gamePanel = .settings(game.id) }
            }
            if let folder = game.installFolder {
                Button("Show Files in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            }
            if model.profileReadiness[game.id]?.needsSetup == true {
                Button("Review Profile…") { model.reviewProfile(for: game) }
            }
            Divider()
            Button("Review Report…") {
                model.reportGameID = game.id
                model.selection = .logs
                model.isReviewingReport = true
            }
        } label: {
            Image(systemName: "ellipsis").font(.headline.bold())
                .frame(width: 42, height: 42).foregroundStyle(.white)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .tint(.white)
        .frame(width: 42, height: 42)
        .background(.black.opacity(0.4), in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.37)).allowsHitTesting(false))
        .disabled(model.isBusy)
        .accessibilityLabel("More actions for \(game.name)")
        .help("More actions")
    }

    private func arrow(_ label: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(label, systemImage: symbol, action: action)
            .labelStyle(.iconOnly).buttonStyle(HeroButtonStyle(compact: true)).help(label)
    }
}

struct HeroButtonStyle: ButtonStyle {
    var primary = false
    var compact = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(primary ? Color.black : .white)
            .padding(.horizontal, compact ? 0 : primary ? 25 : 19)
            .frame(minWidth: compact ? 42 : 0, minHeight: 42)
            .background(primary ? .white : Color.black.opacity(0.48), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.37)))
            .contentShape(Capsule())
            .opacity(!enabled ? 0.72 : configuration.isPressed ? 0.77 : 1)
    }
}
