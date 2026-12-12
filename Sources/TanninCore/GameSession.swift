import Foundation

/// Shared by the page, menu and sidebar. A Steam request is only a handoff.
public enum GameAction: Equatable, Sendable {
    case running, starting, checking, blocked, install, installing, setup, saveAndPlay, retry, openSteam, play

    public static func resolve(install: LibraryGame.Install, running: Bool, starting: Bool,
                               checked: Bool, blocked: Bool, setup: Bool, edited: Bool,
                               failed: Bool, handoffFailed: Bool) -> Self {
        if running { return .running }
        if starting { return .starting }
        if !checked { return .checking }
        if install == .installing { return .installing }
        if blocked { return .blocked }
        if handoffFailed { return .openSteam }
        if install == .notInstalled { return .install }
        if setup { return .setup }
        if edited { return .saveAndPlay }
        return failed ? .retry : .play
    }

    public var canLaunch: Bool { self == .play || self == .retry }

    public var status: String {
        switch self {
        case .running: "Running"
        case .starting: "Starting in Steam…"
        case .checking: "Checking Steam…"
        case .blocked: "Steam Play needs attention"
        case .install: "Not installed"
        case .installing: "Installing in Steam"
        case .setup: "Installed"
        case .saveAndPlay: "Unsaved changes"
        case .retry: "The game didn’t start"
        case .openSteam: "Steam didn’t respond"
        case .play: "Ready to play"
        }
    }
}

public struct LaunchRequests: Sendable {
    private var requests: [String: UUID] = [:]
    public init() {}
    public var isEmpty: Bool { requests.isEmpty }
    public func contains(_ id: String) -> Bool { requests[id] != nil }

    public mutating func begin(_ id: String) -> UUID? {
        guard requests[id] == nil else { return nil }
        let token = UUID()
        requests[id] = token
        return token
    }

    @discardableResult public mutating func finish(_ id: String, token: UUID) -> Bool {
        guard requests[id] == token else { return false }
        requests[id] = nil
        return true
    }
}

extension Library {
    public func matching(_ query: String) -> Library {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return self }
        return Library(installed: installed.filter { $0.name.localizedStandardContains(term) },
                       notInstalled: notInstalled.filter { $0.name.localizedStandardContains(term) })
    }
}

/// Check both Windows runners and native games in Steam libraries. Avoid interpreting arguments
/// (e.g. a Finder path or Tannin itself) as the executable of a native game.
public enum GameActivity: Equatable, Sendable {
    case idle, active, unknown

    static func inspect(commands: String, paths: Paths) -> Self {
        let runners = ["launchers/", "runners/"].map { paths.notproton.appending(path: $0).path + "/" }
        if commands.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .unknown }
        for command in commands.split(separator: "\n") {
            let line = command.trimmingCharacters(in: .whitespaces)
            if runners.contains(where: line.contains) || line.lowercased().contains("/steamapps/common/") {
                return .active
            }
        }
        return .idle
    }

    public static func current(paths: Paths = .live) -> Self {
        guard SteamAddon(paths: paths).isTheRealSteam else { return .idle }
        guard let processes = try? Shell.run("/bin/ps", ["-axww", "-o", "comm="]), processes.ok else { return .unknown }
        if WindowsGames.anyRunning(paths: paths) { return .active }
        return inspect(commands: processes.stdout, paths: paths)
    }

    public func requireIdle() throws {
        switch self {
        case .idle: break
        case .active: throw UpkeepError.gameRunning
        case .unknown: throw GameSaveError.cannotVerifyIdle
        }
    }
}

extension SteamConfig {
    public var settingsFile: URL? { try? localConfig() }
}

public enum GameSaveError: Error, Equatable, CustomStringConvertible {
    case accountChanged, conflict, verification, restore, cannotVerifyIdle, needsRestart, reopen
    public var description: String {
        switch self {
        case .accountChanged: "The Steam account changed. Switch back to save these settings."
        case .conflict: "These settings changed outside Tannin. Review the new values before saving."
        case .verification: "Tannin couldn’t verify the change. Your edits are still available."
        case .restore: "Some settings may have changed. Check the saved values in Steam before you try again."
        case .cannotVerifyIdle: "Tannin couldn’t check for running games. Quit your games and Steam, then try again."
        case .needsRestart: "Steam opened while you were editing. Try saving again to confirm the restart."
        case .reopen: "Your settings are saved. Open Steam to continue."
        }
    }
}

/// Only Tannin-owned settings participate in conflict detection. Other arguments are merged afresh
/// after Steam finishes writing localconfig.vdf at shutdown.
public struct GameEdits: Sendable, Equatable {
    public let original: GameSettings
    public let originalWindow: FixedWindow.Size?
    public var settings: GameSettings
    public var window: FixedWindow.Size?

    public init(saved: GameSettings, window: FixedWindow.Size?) {
        original = saved.normalized
        originalWindow = window
        settings = original
        self.window = window
    }

    public var changed: Bool { original != settings.normalized || originalWindow != window }

    public func conflicts(with saved: GameSettings, window current: FixedWindow.Size?) -> Bool {
        (settings.normalized != original && saved.normalized != original && saved.normalized != settings.normalized)
            || (window != originalWindow && current != originalWindow && current != window)
    }

    public func rebased(on saved: GameSettings, window current: FixedWindow.Size?) -> Self {
        var new = Self(saved: saved, window: current)
        if original != settings.normalized { new.settings = settings }
        if originalWindow != window { new.window = window }
        return new
    }

    public func apply(appID: String, account: URL?, paths: Paths, restartApproved: Bool) throws {
        let config = SteamConfig(paths: paths)
        let steam = SteamInstall(paths: paths)
        let fixed = FixedWindow(paths: paths)
        let changedOptions = original != settings.normalized
        guard let account, config.settingsFile == account else { throw GameSaveError.accountChanged }
        let restart = changedOptions && steam.isRunning()
        if restart {
            guard restartApproved else { throw GameSaveError.needsRestart }
            try SteamAddon(paths: paths).stopSteam()
        }
        do {
            guard config.settingsFile == account else { throw GameSaveError.accountChanged }
            if changedOptions { try GameActivity.current(paths: paths).requireIdle() }
            let store = EngineStore(paths: paths)
            let engine = store.engine(for: appID) ?? store.main()
            let old = config.launchOptions(appID: appID) ?? ""
            let oldSize = fixed.size(appID: appID)
            guard !conflicts(with: GameSettings(parsing: old), window: oldSize) else { throw GameSaveError.conflict }
            let merged = changedOptions ? settings.launchOptions(merging: old, engine: engine) : old
            try Self.write(old: old, new: merged, oldSize: oldSize, newSize: originalWindow == window ? oldSize : window,
                           readOptions: { config.launchOptions(appID: appID) ?? "" },
                           writeOptions: { value in
                               guard config.settingsFile == account else { throw GameSaveError.accountChanged }
                               try config.setLaunchOptions(appID: appID, value)
                           },
                           readSize: { fixed.size(appID: appID) },
                           writeSize: { try fixed.set($0, appID: appID) })
        } catch {
            if restart { try? SteamLauncher(paths: paths).openSteam() }
            throw error
        }
        if restart {
            do { try SteamLauncher(paths: paths).openSteam() }
            catch { throw GameSaveError.reopen }
        }
    }

    static func write(old: String, new: String, oldSize: FixedWindow.Size?, newSize: FixedWindow.Size?,
                      readOptions: () -> String, writeOptions: (String) throws -> Void,
                      readSize: () -> FixedWindow.Size?, writeSize: (FixedWindow.Size?) throws -> Void) throws {
        var attemptedOptions = false
        var attemptedSize = false
        do {
            if new != old {
                guard readOptions() == old else { throw GameSaveError.conflict }
                attemptedOptions = true
                try writeOptions(new)
                guard readOptions() == new else { throw GameSaveError.verification }
            }
            if oldSize != newSize {
                guard readSize() == oldSize else { throw GameSaveError.conflict }
                attemptedSize = true
                try writeSize(newSize)
                guard readSize() == newSize else { throw GameSaveError.verification }
            }
        } catch {
            if attemptedSize, readSize() == newSize { try? writeSize(oldSize) }
            if attemptedOptions, readOptions() == new { try? writeOptions(old) }
            guard (!attemptedOptions || readOptions() == old), (!attemptedSize || readSize() == oldSize) else {
                throw GameSaveError.restore
            }
            throw error
        }
    }
}
