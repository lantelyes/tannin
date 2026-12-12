import SwiftUI
import TanninCore

struct NoGamesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL

    private var title: String {
        if let problem = model.problem { return problem.title }
        return model.library.installed.isEmpty ? "No Windows Games Installed" : "Choose a Game"
    }

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "gamecontroller")
        } description: {
            if let problem = model.problem { Text(problem.explanation) }
            else if model.library.installed.isEmpty { Text("Install a Windows game in Steam to see it here.") }
        } actions: {
            Group {
                switch model.problem {
                case .steamMissing:
                    Button("Get Steam") { openURL(URL(string: "https://store.steampowered.com/about/")!) }
                case .setupIncomplete:
                    Button("Continue Setup") { openWindow(id: WindowID.setup) }
                case .off:
                    Button("Enable Steam Play…") { model.isShowingSteamPlaySheet = true }
                case .steamUpdated, .otherTool:
                    Button("Open Steam Play") { model.selection = .steamPlay }
                case nil:
                    if model.library.installed.isEmpty {
                        Button("Open Steam Library") { model.openSteamLibrary() }
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isBusy)
        }
        .navigationTitle("Tannin")
        .toolbar(removing: .title)
    }
}
