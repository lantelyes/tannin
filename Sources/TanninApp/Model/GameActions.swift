import AppKit
import TanninCore

extension AppModel {
    private func key(_ game: LibraryGame) -> DraftKey { DraftKey(account: account, id: game.appID) }

    func edits(_ game: LibraryGame) -> GameEdits {
        let id = game.appID
        return drafts[key(game)] ?? GameEdits(saved: game.settings, window: fixedWindows[id],
                                                profile: profileReadiness[id].map { $0 != .off },
                                                wine: gameEngines[id]?.pin, engine: gameEngines[id]?.runsOn,
                                                libraryWine: engines.first(where: \.isDefault)?.spec,
                                                backup: environmentCopies[id], hasEnvironment: gamesWithEnvironment.contains(id))
    }

    func update(_ game: LibraryGame, _ change: (inout GameEdits) -> Void) {
        var next = edits(game)
        change(&next)
        drafts[key(game)] = next.changed ? next : nil
    }

    func revert(_ game: LibraryGame) { drafts[key(game)] = nil }

    func requestsVulkan(_ game: LibraryGame) -> Bool {
        profileReadiness[game.appID] == .ready && game.settings.layer == .automatic && vulkanRequests.contains(game.appID)
    }

    func action(for game: LibraryGame) -> GameAction {
        let id = game.appID
        return .resolve(install: pendingInstalls.contains(id) ? .installing : game.install,
                        running: runningGames.contains(id), starting: launches.contains(id), checked: status != nil,
                        blocked: problem != nil, setup: profileSetupID == id || profileReadiness[id]?.needsSetup == true,
                        edited: drafts[key(game)] != nil, failed: launchTimeouts.contains(id) || profileFailure(id) != nil,
                        handoffFailed: handoffFailures.contains(id))
    }

    var gameWaitDescription: String {
        let names = library.installed.filter { runningGames.contains($0.appID) }.map(\.name)
        return names.isEmpty ? "Waiting for games to quit" : "Waiting for \(names.formatted(.list(type: .and))) to quit"
    }

    func waitForGames() async -> Bool {
        guard !fixtureActive, !waitingForGames, launches.isEmpty else { return false }
        // Set the interlock before suspending, including during the first process check.
        waitingForGames = true
        waitCancelled = false
        defer { waitingForGames = false; showGameWaitNotice = false }
        while !waitCancelled && !Task.isCancelled {
            let state = await Task.detached { GameActivity.current() }.value
            if waitCancelled || Task.isCancelled { return false }
            switch state {
            case .idle: return true
            case .unknown:
                fail(GameSaveError.cannotVerifyIdle, title: "Quit Steam before continuing")
                return false
            case .active:
                // Regular refreshes pause while a save is waiting. Recheck which games we can name.
                let ids = library.installed.map(\.appID)
                let active = await Task.detached {
                    let window = FixedWindow(paths: .app)
                    return Set(ids.filter { window.isRunning(appID: $0) })
                }.value
                if waitCancelled || Task.isCancelled { return false }
                runningGames = active
                showGameWaitNotice = true
                try? await Task.sleep(for: .seconds(1))
            }
        }
        return false
    }

    func previewRequestsVulkan(_ game: LibraryGame) -> Bool {
        guard edits(game).profile == true, edits(game).settings.layer == .automatic else { return false }
        if fixtureActive || game.settings.layer == .automatic { return profileReadiness[game.appID] == .ready && vulkanRequests.contains(game.appID) }
        guard profileReadiness[game.appID] == .ready else { return false }
        let options = edits(game).settings.launchOptions(merging: game.launchOptions, engine: engine(for: game.appID))
        return ProfileRuntime.requestsVulkan(game.appID, options: options, install: game.installFolder, paths: .app)
    }

    func effectiveLayer(_ game: LibraryGame, settings: GameSettings) -> GraphicsLayer? {
        GraphicsLayer.inEffect(chosen: settings.layer, is32Bit: game.isInstalled ? game.is32Bit : nil,
                               toolkitAdded: d3dMetalIsAdded, lastRan: game.isInstalled ? layerUsage[game.appID] : nil)
    }

    /// Retain per-renderer values in memory until Save. Never drop a user's unrelated command-line flags.
    func saving(_ game: LibraryGame) -> GameEdits {
        var edit = edits(game)
        if edit.settings != edit.original {
            edit.settings = edit.settings.keeping(onlyWhatAppliesTo: effectiveLayer(game, settings: edit.settings))
        }
        return edit
    }

    func needsRestart(_ game: LibraryGame) -> Bool {
        let edit = saving(game)
        return status?.steamRunning == true && edit.editsSteam
    }

    @discardableResult
    func save(_ game: LibraryGame, launch: Bool, restartApproved: Bool) async -> Bool {
        let id = game.appID
        let draftKey = key(game)
        guard !fixtureActive, !isBusy, drafts[draftKey] != nil,
              !launch || action(for: game) == .saveAndPlay else { return false }
        let changes = saving(game)
        if changes.editsSteam || changes.profileChanged, !(await waitForGames()) { return false }
        guard !isBusy, draftKey == key(game), changes == saving(game) else { return false }
        activity = "Saving game settings"
        var saved = false
        var reopened = true
        do {
            try await Task.detached {
                try changes.apply(appID: id, account: draftKey.account, paths: .app, restartApproved: restartApproved)
            }.value
            saved = true
        } catch GameSaveError.reopen {
            saved = true
            reopened = false
            handoffFailures.insert(id)
            fail(GameSaveError.reopen, title: "Steam didn’t reopen")
        } catch {
            fail(error, title: "Couldn’t save changes")
        }
        if saved {
            drafts[draftKey] = nil
            if changes.wineChanged { forgetWantedEngine(for: id) }
        }
        await refresh()
        activity = nil
        guard saved, reopened, draftKey == key(game), let current = library.game(id) else { return false }
        if launch { play(current) }
        return true
    }

    /// Save all outstanding games during a single Steam shutdown. Keep uncommitted drafts on failure.
    func saveBeforeQuit(_ games: [LibraryGame], approvedRestart: Bool) async -> Bool {
        guard !fixtureActive, !isBusy, games.count == drafts.count else { return false }
        let changes = games.map { (key($0), saving($0)) }
        guard !changes.contains(where: { $0.1.wineChanged }) else { return false }
        let editingOptions = changes.contains { $0.1.editsSteam }
        let captured = drafts
        if editingOptions, !(await waitForGames()) { return false }
        guard !isBusy, captured == drafts, changes.allSatisfy({ $0.0.account == account }) else { return false }
        activity = "Saving changes"
        var restart = false
        var success = true
        do {
            if editingOptions {
                restart = try await Task.detached {
                    guard SteamInstall(paths: .app).isRunning() else { return false }
                    guard approvedRestart else { throw GameSaveError.needsRestart }
                    try SteamAddon(paths: .app).stopSteam()
                    return true
                }.value
            }
            for (draftKey, edit) in changes {
                try await Task.detached {
                    try edit.apply(appID: draftKey.id, account: draftKey.account, paths: .app, restartApproved: false)
                }.value
                drafts[draftKey] = nil
            }
        } catch {
            success = false
            fail(error, title: "Couldn’t save all changes")
        }
        if restart {
            do { try await Task.detached { try SteamLauncher(paths: .app).openSteam() }.value }
            catch {
                success = false
                fail(error, title: "Steam didn’t reopen")
            }
        }
        if !success { await refresh() }
        activity = nil
        return success && drafts.isEmpty
    }

    func install(_ game: LibraryGame) {
        guard !isBusy, !fixtureActive, action(for: game) == .install else { return }
        let id = game.appID
        pendingInstalls.insert(id)
        Task {
            defer { pendingInstalls.remove(id) }
            do {
                try await Task.detached { try SteamLauncher(paths: .app).send(.install(id)) }.value
                try? await Task.sleep(for: .seconds(4))
                await refresh()
            } catch { handoffFailures.insert(id) }
        }
    }

    func play(_ game: LibraryGame) {
        let id = game.appID
        guard !fixtureActive, !isBusy, let latest = library.game(id), action(for: latest).canLaunch,
              let token = launches.begin(id) else { return }
        launchTimeouts.remove(id)
        Task {
            do {
                let sent = try await Task.detached {
                    guard !FixedWindow(paths: .app).isRunning(appID: id) else { return false }
                    try SteamLauncher(paths: .app).send(.play(id))
                    return true
                }.value
                var running = !sent
                if sent {
                    for _ in 0..<45 {
                        try await Task.sleep(for: .seconds(1))
                        let started = await Task.detached { FixedWindow(paths: .app).isRunning(appID: id) }.value
                        if started { running = true; break }
                    }
                }
                guard launches.finish(id, token: token) else { return }
                if running { runningGames.insert(id) } else { launchTimeouts.insert(id) }
                await refresh()
            } catch {
                if launches.finish(id, token: token) { handoffFailures.insert(id) }
            }
        }
    }

    /// The menu delegates unsaved settings and setup to the page so its confirmations stay visible.
    func reveal(_ game: LibraryGame) {
        search = ""
        selection = .game(game.appID)
    }
}
