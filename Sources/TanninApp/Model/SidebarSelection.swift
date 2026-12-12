/// Every entry point (including setup and the menu bar) routes through this selection.
enum SidebarSelection: Hashable {
    case home, game(String), library, steamPlay, renderers, logs, general, activity

    var showsHome: Bool {
        switch self {
        case .home, .game: true
        default: false
        }
    }
}

enum GamePanel: Hashable, Identifiable {
    case settings(String)
    case profile(String)

    var id: Self { self }
    var appID: String {
        switch self {
        case .settings(let id), .profile(let id): id
        }
    }
}
