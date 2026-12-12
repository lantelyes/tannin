import Foundation

/// A single decision for the setup completion message, button and the page the button opens.
public enum SetupDestination: Equatable, Sendable {
    case scanning
    case installed(String)
    case installing(String)
    case notInstalled(String)
    case empty

    public init(library: Library, selected: String?, scanned: Bool) {
        guard scanned else { self = .scanning; return }
        let selectedGame = selected.flatMap { library.game($0) }
        func preferred(_ install: LibraryGame.Install) -> String? {
            if selectedGame?.install == install { return selectedGame?.appID }
            return library.installed.first { $0.install == install }?.appID
        }
        if let id = preferred(.installed) {
            self = .installed(id)
        } else if let id = preferred(.installing) {
            self = .installing(id)
        } else if let game = selectedGame ?? library.showcase(count: 1).first ?? library.notInstalled.first {
            self = .notInstalled(game.appID)
        } else {
            self = .empty
        }
    }

    public var caption: String {
        switch self {
        case .scanning: "Checking your Steam library…"
        case .installed: "Choose a game to play."
        case .installing: "Check the download in Steam."
        case .notInstalled: "Choose a game to install through Steam."
        case .empty: "Install a Windows game in Steam to get started."
        }
    }
}
