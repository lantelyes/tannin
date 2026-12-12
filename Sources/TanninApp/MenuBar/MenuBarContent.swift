import SwiftUI
import TanninCore

struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(Updates.self) private var updates
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if updates.canUpdate, case let .available(version) = updates.status {
            Button("Update to Tannin \(version)…") {
                NSApp.activate()
                updates.checkNow()
            }
            .disabled(!updates.canCheck)
            Divider()
        }
        Text(model.steamPlayTitle)
        if model.problem != nil || model.health.needsAttention || model.health == .waiting {
            Button("Open Steam Play…") {
                model.selection = .steamPlay
                showApp()
            }
        }
        if model.status != nil, model.problem == nil, !model.library.installed.isEmpty {
            Menu("Games") {
                ForEach(model.library.installed) { game in
                    let action = model.action(for: game)
                    let command = SteamMenuCommand(action)
                    Button(title(game, action)) {
                        guard let latest = model.library.game(game.appID) else { return }
                        command.perform(ifCurrent: SteamMenuCommand(model.action(for: latest)), busy: model.isBusy) {
                            switch $0 {
                            case .play: model.play(latest)
                            case .showInSteam: model.showInSteam(latest)
                            case .review:
                                model.reveal(latest)
                                showApp()
                            case .openSteam: model.openSteam()
                            }
                        }
                    }
                    .disabled(!command.enabled(busy: model.isBusy))
                }
            }
        }
        Divider()
        Button("Open Tannin", action: showApp)
        Button("Open Steam") { model.openSteam() }
            .disabled(!SteamMenuCommand.openSteam.enabled(busy: model.isBusy))
        Divider()
        Button("Quit Tannin") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private func showApp() {
        openWindow(id: WindowID.main)
        NSApp.activate()
    }

    private func title(_ game: LibraryGame, _ action: GameAction) -> String {
        switch action {
        case .play: "Play \(game.name)"
        case .retry: "Try \(game.name) Again"
        case .running, .installing: "Show \(game.name) in Steam"
        case .setup: model.profileReadiness[game.appID] == .update ? "Update \(game.name) Profile…" : "Set Up \(game.name)…"
        case .saveAndPlay: "Review Changes for \(game.name)…"
        case .starting: "\(game.name) — Starting…"
        default: "Show \(game.name) in Tannin"
        }
    }
}
