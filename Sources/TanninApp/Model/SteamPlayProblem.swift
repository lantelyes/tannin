import TanninCore

/// Why Windows games cannot be started right now, in the app's own terms.
enum SteamPlayProblem: Equatable {
    case steamMissing
    case setupIncomplete
    case off
    case otherTool
    /// Steam moved to a build the Steam add-on does not know, so the add-on installed nothing.
    case steamUpdated

    init?(_ status: TanninStatus) {
        switch status.headline {
        case .ready: return nil
        case .steamMissing: self = .steamMissing
        case .setupIncomplete: self = .setupIncomplete
        case .steamPlayOff: self = .off
        case .foreignTool: self = .otherTool
        case .steamUpdatedPastAddon: self = .steamUpdated
        }
    }

    /// The short line shown under the sidebar and in the menu bar.
    var title: String {
        switch self {
        case .steamMissing: "Steam isn’t installed"
        case .setupIncomplete: "Setup isn’t finished"
        case .off: "Steam Play is off"
        case .steamUpdated: "Unsupported Steam version"
        case .otherTool: "Another tool changed Steam"
        }
    }

    func detail(unsupported: SteamPlayHealth.UnsupportedAction) -> String {
        switch self {
        case .steamMissing: "Install Steam, then open Tannin again"
        case .setupIncomplete: "Open Steam Play to continue"
        case .off: "Enable it in Steam Play"
        case .steamUpdated:
            switch unsupported {
            case .showLogs: "See Logs for details."
            case .checking: "Checking for updates…"
            case .install: "A Tannin update is available."
            case .check(true): "Check for a Tannin update"
            case .check(false): "Open Steam Play for details."
            }
        case .otherTool: "Check Steam Play"
        }
    }

    /// The sentence shown on a game's page.
    var explanation: String {
        switch self {
        case .steamMissing: "Steam isn’t in the Applications folder."
        case .setupIncomplete: "Setup isn’t finished."
        case .off: "Enable Steam Play to start this game."
        case .otherTool: "Another tool has modified Steam. Tannin won’t replace it."
        case .steamUpdated: "This Steam version isn’t supported yet."
        }
    }

    /// Whether this deserves a warning mark, as opposed to simply not being set up yet.
    var isWarning: Bool {
        switch self {
        case .steamUpdated, .otherTool, .steamMissing: true
        case .off, .setupIncomplete: false
        }
    }
}

extension Updates {
    var unsupportedAction: SteamPlayHealth.UnsupportedAction {
        let version: String? = if case let .available(value) = status { value } else { nil }
        return .init(canUpdate: canUpdate, checking: status == .checking, available: version, canCheck: canCheck)
    }
}

extension AppModel {
    private var maintenanceIssue: SteamPlayHealth.Issue? {
        switch upkeepProgress {
        case .failed(let item, _): return .update(item)
        case .permissionDenied: return .permission
        default: break
        }
        switch steamPlayAdd {
        case .failed: return .update(.steamPlay)
        case .refused: return .permission
        case .registrationFailed: return .registration
        case .reopenFailed: return .reopen
        default: return nil
        }
    }

    var health: SteamPlayHealth { .init(status: status, issue: maintenanceIssue) }

    var steamPlayTitle: String {
        switch health {
        case .blocked: problem?.title ?? "Steam Play needs attention"
        case .checking: "Checking Steam…"
        case .attention: "Steam Play needs attention"
        case .waiting: "Waiting for Steam"
        case .ready: "Steam Play is on"
        }
    }

    var steamPlayWarning: Bool { problem?.isWarning == true || health.needsAttention }
}
