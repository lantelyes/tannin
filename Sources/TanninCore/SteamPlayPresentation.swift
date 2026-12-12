/// Display-only state. The readiness checks that permit launching a game are separate.
package enum SteamPlayHealth: Sendable, Equatable {
    case checking, blocked, waiting, ready
    case attention(String)

    package enum Issue: Sendable, Equatable {
        case permission
        case update(Upkeep.Item)
        case registration
        case reopen
    }

    package init(status: TanninStatus?, issue: Issue?) {
        guard let status else { self = .checking; return }
        guard status.headline == .ready else { self = .blocked; return }
        switch issue {
        case .permission: self = .attention("Allow Tannin to update Steam.")
        case .update(.graphicsLayers): self = .attention("The renderer update didn’t finish.")
        case .update(.gameProfiles), .registration: self = .attention("Profiles need to be registered.")
        case .update(.steamPlay): self = .attention("The Steam Play update didn’t finish.")
        case .reopen: self = .attention("Steam didn’t reopen.")
        case nil: self = status.addonLoaded == true ? .ready : .waiting
        }
    }

    package var needsAttention: Bool {
        if case .attention = self { return true }
        return false
    }

    package static func showsUpdateShortcut(pending: Bool, busy: Bool, onSteamPlayPage: Bool) -> Bool {
        pending && !busy && !onSteamPlayPage
    }

    /// A local trial has no feed. A busy updater still has a feed.
    package enum UnsupportedAction: Sendable, Equatable {
        case showLogs, checking, install(String), check(enabled: Bool)

        package init(canUpdate: Bool, checking: Bool, available: String?, canCheck: Bool) {
            if !canUpdate { self = .showLogs }
            else if checking { self = .checking }
            else if let available { self = .install(available) }
            else { self = .check(enabled: canCheck) }
        }
    }
}

/// Re-evaluate when an open menu sends its action. Never translate a stale click to a different command.
package enum SteamMenuCommand: Equatable, Sendable {
    case openSteam, showInSteam, play, review

    package init(_ game: GameAction) {
        switch game {
        case .play, .retry: self = .play
        case .running, .installing: self = .showInSteam
        default: self = .review
        }
    }

    package func enabled(busy: Bool) -> Bool { self == .review || !busy }

    package func perform(ifCurrent current: Self, busy: Bool, send: (Self) -> Void) {
        guard current == self, enabled(busy: busy) else { return }
        send(self)
    }
}
