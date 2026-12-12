import SwiftUI
import TanninCore

struct ShowcaseNavigation: View {
    @Environment(AppModel.self) private var model
    @Environment(Updates.self) private var updates
    let overArtwork: Bool

    private var hasNews: Bool {
        if case .available = updates.status { return true }
        return model.steamPlayWarning || model.hasPendingActivity
    }

    var body: some View {
        ZStack {
            Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture())
            HStack(spacing: 3) {
                tab("Home", "gamecontroller", isOn: model.selection?.showsHome ?? true, shortcut: "1") {
                    if let last = model.lastGameID.flatMap(model.library.game) ?? model.library.featuredGame {
                        model.selection = .game(last.appID)
                    } else { model.selection = .home }
                }
                tab("Library", "square.grid.2x2", isOn: model.selection == .library, shortcut: "2") {
                    model.selection = .library
                }
                tab("Manage", "slider.horizontal.3", isOn: !(model.selection?.showsHome ?? true) && model.selection != .library, shortcut: "3") {
                    model.selection = .steamPlay
                }
            }
            .padding(4)
            .background(backplate, in: Capsule())
            .overlay(Capsule().strokeBorder(border))
            HStack(spacing: 9) {
                Spacer()
                small("Search games", symbol: "magnifyingglass") {
                    model.selection = .library
                    model.focusSearch = true
                }.keyboardShortcut("f", modifiers: .command)
                small("Activity", symbol: "arrow.down.circle") { model.selection = .activity }
                    .overlay(alignment: .topTrailing) {
                        if hasNews { Circle().fill(Color.orange).frame(width: 9, height: 9).allowsHitTesting(false) }
                    }
                    .accessibilityValue(hasNews ? "Updates or activity" : "")
                small("Settings", symbol: "gearshape") { model.selection = .general }
            }
            .padding(.trailing, 21)
        }
        .fixedSize(horizontal: false, vertical: false)
        .frame(height: 62)
    }

    private var border: Color { overArtwork ? .white.opacity(0.27) : .primary.opacity(0.08) }
    private var backplate: Color { overArtwork ? .black.opacity(0.44) : .primary.opacity(0.045) }

    private func small(_ title: String, symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                .frame(width: 35, height: 35)
                .foregroundStyle(overArtwork ? Color.white : Color.primary)
                .background(backplate, in: Circle()).overlay(Circle().strokeBorder(border))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }

    private func tab(_ title: String, _ symbol: String, isOn: Bool, shortcut: KeyEquivalent,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).accessibilityHidden(true)
                Text(title)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16).frame(height: 32)
            .foregroundStyle(overArtwork ? (isOn ? Color.black : .white) : .primary)
            .background(isOn ? (overArtwork ? .white : Color.duskSurface) : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .keyboardShortcut(shortcut, modifiers: .command)
    }
}
