import Foundation

/// The work still needed for an installed game's enabled profile.
public enum ProfileReadiness: Equatable, Sendable {
    case off, ready, install(EngineSpec, bytes: Int64), use(EngineSpec), apply, update, recover, reopen, blocked(String)
}

public enum ProfileSetupStage: Equatable, Sendable {
    case installing, waitingForGame, applying, updating, openingSteam
}

public struct ProfileSetup: Sendable {
    public let store: GameProfileStore
    private var paths: Paths { store.paths }

    public init(store: GameProfileStore = .init()) { self.store = store }

    private func journal(_ id: String) -> URL { store.root.appending(path: "setup/\(id).json") }

    /// Inspect the library once. Games using the same Wine version share the runner and helper checks.
    public func inspect(_ ids: [String]) -> [String: ProfileReadiness] {
        let engines = EngineStore(paths: paths)
        let config = SteamConfig(paths: paths)
        let mapped = config.compatTools()
        let fallback = engines.defaultEngine()
        var validRunners: [EngineSpec: Bool] = [:]
        var validDrivers: [EngineSpec: Bool] = [:]
        var result: [String: ProfileReadiness] = [:]
        for id in ids where store.hasProfile(id) {
            do {
                guard store.isEnabled(id) else { result[id] = .off; continue }
                let url = journal(id)
                if FileManager.default.fileExists(atPath: url.path) {
                    let checkpoint = try load(url)
                    if checkpoint.finished && checkpoint.restart { result[id] = .reopen }
                    else { result[id] = checkpoint.updatingProfile == true ? .update : .recover }
                    continue
                }
                let catalog = try store.effectiveCatalog(id)
                let profile = try catalog.load(id)
                guard let required = EngineSpec.all.first(where: { $0.build == profile.game.engine }) else {
                    throw ProfileError("This profile requires an unsupported Wine version.")
                }
                let tool = ProfileSteamTool(store: store, spec: required)
                let selected = tool.underlyingTool(mapped[id], for: id)
                if let selected, !selected.isEmpty, EngineSpec.named(tool: selected) == nil {
                    result[id] = .blocked("This game uses a different Steam compatibility tool.")
                    continue
                }
                guard NotProtonKit(paths: paths).stagedVersion == Pins.notProtonVersion,
                      SteamAddon(paths: paths).installedVersion() == Pins.notProtonVersion,
                      FileManager.default.fileExists(atPath: NotProtonKit(paths: paths).payload.appending(path: "run").path)
                else { result[id] = .blocked("Open Steam Play to finish updating the Steam bridge."); continue }
                guard let fallback, Runner.listedTools(paths: paths).contains(fallback.toolName) else { result[id] = .blocked("Finish setting up Steam Play first."); continue }
                if validRunners[required] == nil {
                    validRunners[required] = engines.isInstalled(required) &&
                        !Runner(paths: paths, spec: required).verify().contains { $0.state == .broken }
                }
                if validRunners[required] != true {
                    let archive = Downloader(paths: paths).destination(for: required.pin)
                    let cached = Engine(paths: paths, spec: required).isInstalled || (required.pin.size != nil && Hashing.fileSize(archive) == required.pin.size)
                    let partial = Hashing.fileSize(archive.appendingPathExtension("part")) ?? 0
                    let bytes = cached ? 0 : max(0, (required.pin.size ?? 0) - partial)
                    result[id] = .install(required, bytes: bytes)
                } else if (selected.flatMap(EngineSpec.named(tool:)) ?? fallback) != required {
                    result[id] = .use(required)
                } else if mapped[id] != tool.name {
                    result[id] = .apply
                } else {
                    if validDrivers[required] == nil { validDrivers[required] = tool.installedDriverIsUsable }
                    result[id] = validDrivers[required] == true
                        ? try tool.installedProfileState(profile, usesBundledRecipe: catalog.root == store.catalog.root)
                        : .apply
                }
            } catch { result[id] = .blocked(String(describing: error)) }
        }
        return result
    }

    // Write before touching Steam. A retry can restore just this game's choices, even after a process exit.
    struct Checkpoint: Codable {
        var restart: Bool
        var captured = false
        var mapping: String?
        var options: String?
        // Absent in pre-0.12 journals. Never infer ownership of saved launch options.
        var account: URL?
        var record: Data?
        var backupID = UUID()
        var backedUp = false
        var finished = false
        var updatingProfile: Bool?
    }

    private func load(_ url: URL) throws -> Checkpoint {
        try JSONDecoder().decode(Checkpoint.self, from: Data(contentsOf: url))
    }

    func capture(_ saved: inout Checkpoint, id: String, tool: ProfileSteamTool, config: SteamConfig) throws {
        let account = try config.localConfig()
        guard saved.account == nil || saved.account == account else { throw GameSaveError.accountChanged }
        let mapping = try VDF.load(paths.steamConfig).value(at: SteamConfig.mappingPath + [id])
        saved.mapping = mapping.map { VDF.serialize(.object([VDFPair(id, $0)])) }
        saved.account = account
        saved.options = try VDF.load(account).value(at: SteamConfig.launchOptionsPath(id))?.string
        let record = tool.record(id)
        saved.record = FileManager.default.fileExists(atPath: record.path) ? try Data(contentsOf: record) : nil
        saved.captured = true
    }

    func restore(_ saved: Checkpoint, id: String, tool: ProfileSteamTool, config: SteamConfig) throws {
        guard saved.captured else { return }
        // Validate before changing even shared routing, including on the error recovery path.
        if let account = saved.account, config.settingsFile != account { throw GameSaveError.accountChanged }
        let mapping = try saved.mapping.flatMap { try VDF.parse($0)[id] }
        let path = SteamConfig.mappingPath + [id]
        if try VDF.load(paths.steamConfig).value(at: path) != mapping {
            try config.edit(paths.steamConfig) { vdf in
                if let mapping { vdf.set(mapping, at: path) } else { vdf.remove(at: path) }
            }
        }
        // A legacy checkpoint may restore its shared tool, never another account's launch options.
        if let account = saved.account, try VDF.load(account).value(at: SteamConfig.launchOptionsPath(id))?.string != saved.options {
            guard config.settingsFile == account else { throw GameSaveError.accountChanged }
            let path = SteamConfig.launchOptionsPath(id)
            try config.edit(account) { vdf in
                if let options = saved.options { vdf.set(.string(options), at: path) } else { vdf.remove(at: path) }
            }
        }
        let record = tool.record(id)
        if let data = saved.record { try ProfileAuthoring.write(data, to: record) }
        else if FileManager.default.fileExists(atPath: record.path) { try FileManager.default.removeItem(at: record) }
    }

    public func run(_ id: String, context: WorkContext, approvedAccount: URL?,
                    reviewedBackup: EnvironmentCopy.Info? = nil,
                    restartApproved: Bool = false, stage: @Sendable (ProfileSetupStage) -> Void) throws {
        try GameProfile.validateAppID(id)
        try ProfileRuntime.lock(store.root.appending(path: "setup.lock")) {
            try runLocked(id, context: context, approvedAccount: approvedAccount, reviewedBackup: reviewedBackup,
                          restartApproved: restartApproved, stage: stage)
        }
    }

    private func runLocked(_ id: String, context: WorkContext, approvedAccount: URL?, reviewedBackup: EnvironmentCopy.Info?,
                           restartApproved: Bool, stage: @Sendable (ProfileSetupStage) -> Void) throws {
        let config = SteamConfig(paths: paths)
        guard let approvedAccount else { throw GameSaveError.accountChanged }
        func verifyAccount() throws {
            guard config.settingsFile == approvedAccount else { throw GameSaveError.accountChanged }
        }
        try verifyAccount()
        let state = inspect([id])[id]
        if state == .ready { return }
        if case .blocked(let message) = state { throw ProfileError(message) }
        guard store.isEnabled(id), let profile = try? store.effectiveCatalog(id).load(id),
              let required = EngineSpec.all.first(where: { $0.build == profile.game.engine }) else {
            throw ProfileError("This game profile is unavailable.")
        }
        let fm = FileManager.default
        let tool = ProfileSteamTool(store: store, spec: required)
        let file = journal(id)
        var previous = fm.fileExists(atPath: file.path) ? try load(file) : nil
        if let owner = previous?.account, owner != approvedAccount { throw GameSaveError.accountChanged }
        let steam = SteamInstall(paths: paths)
        if previous?.finished == true {
            if previous?.restart == true && !steam.isRunning() { try SteamLauncher(paths: paths).openSteam() }
            try fm.removeItem(at: file)
            return
        }
        let engines = EngineStore(paths: paths)
        func waitForGames() throws {
            if WindowsGames.anyRunning(paths: paths) {
                stage(.waitingForGame)
                repeat {
                    try context.cancellation?.check()
                    Thread.sleep(forTimeInterval: 1)
                } while WindowsGames.anyRunning(paths: paths)
            }
        }
        guard try Hashing.sha256(of: NotProtonKit(paths: paths).payload.appending(path: "run")) == ProfileSteamTool.stockDigest else {
            throw ProfileError("Open Steam Play to repair the Steam bridge.")
        }
        if !engines.isInstalled(required) || Runner(paths: paths, spec: required).verify().contains(where: { $0.state == .broken }) {
            if Runner(paths: paths, spec: required).exists { try waitForGames() }
            stage(.installing)
            try engines.install(required, context)
            guard !Runner(paths: paths, spec: required).verify().contains(where: { $0.state == .broken }) else {
                throw ProfileError("The Wine runner could not be verified.")
            }
        }
        try context.cancellation?.check()
        try waitForGames()
        stage(state == .update ? .updating : .applying)
        try verifyAccount()
        guard store.isEnabled(id) else { throw GameSaveError.conflict }
        let wasOpen = steam.isRunning()
        guard !wasOpen || restartApproved else {
            throw ProfileError("Steam opened during setup. Review the restart and try again.")
        }
        let restart = wasOpen || previous?.restart == true
        var checkpoint = previous ?? Checkpoint(restart: restart, updatingProfile: state == .update)
        if !checkpoint.captured { checkpoint.account = approvedAccount }
        checkpoint.restart = restart
        try ProfileAuthoring.write(checkpoint, to: file)
        previous = checkpoint
        do {
            if wasOpen { try SteamAddon(paths: paths).stopSteam() }
            guard !steam.isRunning(), !WindowsGames.anyRunning(paths: paths) else { throw UpkeepError.gameRunning }
            try verifyAccount()
            let mapping = config.compatTool(appID: id)
            if checkpoint.updatingProfile == true && (mapping != tool.name || engines.engine(for: id) != required || !store.isEnabled(id)) {
                try fm.removeItem(at: file)
                throw ProfileError("The game’s settings changed. Check its profile and try again.")
            }
            if let selected = tool.underlyingTool(mapping, for: id), EngineSpec.named(tool: selected) == nil {
                throw ProfileError("This game uses a different Steam compatibility tool.")
            }
            if checkpoint.captured {
                try restore(checkpoint, id: id, tool: tool, config: config)
            }
            if checkpoint.updatingProfile != true && (!checkpoint.captured || checkpoint.account == nil) {
                // After legacy routing recovery, take a fresh snapshot of the reviewed account.
                checkpoint.account = approvedAccount
                try capture(&checkpoint, id: id, tool: tool, config: config)
            }
            try ProfileAuthoring.write(checkpoint, to: file)
            previous = checkpoint
            guard let from = engines.engine(for: id) else { throw EngineStoreError.isTheOnlyOne }
            if from != required, checkpoint.backedUp {
                let copies = EnvironmentCopy(paths: paths)
                if copies.environment(appID: id) != nil, copies.info(appID: id)?.setupID != checkpoint.backupID {
                    throw ProfileError("The backup changed after setup paused. Check the Windows environment before resuming.")
                }
            }
            if from != required && !checkpoint.backedUp {
                let copies = EnvironmentCopy(paths: paths)
                if copies.info(appID: id)?.setupID != checkpoint.backupID {
                    guard copies.info(appID: id) == reviewedBackup else {
                        throw ProfileError("The backup changed. Review it before setting up this game.")
                    }
                    try verifyAccount()
                    try copies.make(appID: id, from: from, to: required, setupID: checkpoint.backupID)
                }
                checkpoint.backedUp = true
                try ProfileAuthoring.write(checkpoint, to: file)
                previous = checkpoint
            }
            try verifyAccount()
            try tool.install(ids: [id], updateMappings: false)
            if from != required || config.compatTool(appID: id) != tool.name {
                let pin = from == required ? engines.pin(appID: id) : required
                try verifyAccount()
                try GameMove(paths: paths).move(appID: id, to: pin, now: Date(), backupMade: true)
            }
            try verifyAccount()
            guard config.compatTool(appID: id) == tool.name, engines.engine(for: id) == required,
                  tool.payloadIsCurrent(ids: [id]),
                  try tool.installedProfileState(profile, usesBundledRecipe: store.effectiveCatalog(id).root == store.catalog.root) == .ready
            else { throw ProfileError("Steam’s game profile could not be verified.") }
            checkpoint.finished = true
            try ProfileAuthoring.write(checkpoint, to: file)
        } catch {
            let failure = error
            var recoveryError: Error?
            if var saved = previous, saved.captured, !steam.isRunning() {
                do {
                    try verifyAccount()
                    let selected = tool.underlyingTool(config.compatTool(appID: id), for: id)
                    if selected == nil || EngineSpec.named(tool: selected ?? "") != nil {
                        try restore(saved, id: id, tool: tool, config: config)
                        saved.captured = false
                        try ProfileAuthoring.write(saved, to: file)
                    }
                } catch { recoveryError = error }
            }
            if restart && !steam.isRunning() {
                do { try SteamLauncher(paths: paths).openSteam() } catch { recoveryError = error }
            }
            throw recoveryError ?? failure
        }
        if restart {
            stage(.openingSteam)
            try SteamLauncher(paths: paths).openSteam()
        }
        try fm.removeItem(at: file)
    }
}
