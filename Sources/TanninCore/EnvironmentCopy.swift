import Darwin
import Foundation

public enum EnvironmentCopyError: Error, CustomStringConvertible {
    case noEnvironment
    case noCopy
    case damagedCopy

    public var description: String {
        switch self {
        case .noEnvironment: return "This game doesn’t have a Windows environment yet. Steam creates one the first time you play it."
        case .noCopy: return "There’s no backup of this game’s Windows environment to restore."
        case .damagedCopy: return "Tannin couldn’t read the existing backup. It hasn’t been replaced."
        }
    }
}

/// A copy of one game's Windows environment (its Wine prefix: settings, and for some games their saves), made
/// before the game moves to another Wine version so the move can be undone. One copy is kept per game, the newest.
/// Copies are APFS clones, so they take almost no room until the game changes its files.
public struct EnvironmentCopy: Sendable {
    public struct Info: Codable, Sendable, Equatable {
        public var made: Date
        /// The Wine version the game was on when the copy was made, and the one it was moving to.
        public var fromWine: String
        public var toWine: String
        /// Links a completed backup to an interrupted per-game setup.
        var setupID: UUID?

        public init(made: Date, fromWine: String, toWine: String) {
            self.made = made
            self.fromWine = fromWine
            self.toWine = toWine
        }
    }

    public let paths: Paths

    public init(paths: Paths = .live) { self.paths = paths }

    /// The game's Windows environment in Steam's library, if it has one.
    public func environment(appID: String) -> URL? {
        SteamInstall(paths: paths).libraries()
            .map { $0.appending(path: "steamapps/compatdata/\(appID)") }
            .first { FileManager.default.fileExists(atPath: $0.appending(path: "pfx").path) }
    }

    private func folder(_ appID: String) -> URL { paths.environments.appending(path: appID) }
    private func copy(_ appID: String) -> URL { folder(appID).appending(path: "compatdata") }
    private func infoFile(_ appID: String) -> URL { folder(appID).appending(path: "copy.json") }

    /// What is known about the game's copy, or nil when there is none.
    public func info(appID: String) -> Info? {
        guard FileManager.default.fileExists(atPath: copy(appID).path),
              let data = try? Data(contentsOf: infoFile(appID)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Info.self, from: data)
    }

    /// Copies the game's environment, replacing an older copy. A game that has never been started has nothing
    /// to copy, which is not an error: it returns nil.
    @discardableResult
    public func make(appID: String, from: EngineSpec, to: EngineSpec, now: Date = Date()) throws -> Info? {
        try make(appID: appID, from: from, to: to, now: now, setupID: nil)
    }

    @discardableResult
    func make(appID: String, from: EngineSpec, to: EngineSpec, now: Date = Date(), setupID: UUID?) throws -> Info? {
        guard let environment = environment(appID: appID) else { return nil }
        let fm = FileManager.default
        let fresh = paths.environments.appending(path: ".copy-\(UUID())")
        try fm.createDirectory(at: fresh, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: fresh) }
        try Shell.check("/bin/cp", ["-c", "-R", environment.path, fresh.appending(path: "compatdata").path])
        var info = Info(made: now, fromWine: from.wine, toWine: to.wine)
        info.setupID = setupID
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(info).write(to: fresh.appending(path: "copy.json"), options: .atomic)
        let destination = folder(appID)
        if fm.fileExists(atPath: destination.path) {
            guard self.info(appID: appID) != nil else { throw EnvironmentCopyError.damagedCopy }
            guard renameatx_np(AT_FDCWD, fresh.path, AT_FDCWD, destination.path, UInt32(RENAME_SWAP)) == 0
            else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        } else {
            try fm.moveItem(at: fresh, to: destination)
        }
        return info
    }

    /// Puts the copy back in place of the game's present environment, which goes to the Trash.
    /// The copy itself is kept.
    public func restore(appID: String) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: copy(appID).appending(path: "pfx").path) else { throw EnvironmentCopyError.noCopy }
        let library = SteamInstall(paths: paths).libraries().first {
            fm.fileExists(atPath: $0.appending(path: "steamapps/compatdata/\(appID)").path)
        } ?? paths.steamData
        let place = library.appending(path: "steamapps/compatdata/\(appID)")
        let fresh = place.deletingLastPathComponent().appending(path: "Tannin-\(appID)-\(UUID().uuidString)")
        try fm.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        var stagedOnly = true
        defer { if stagedOnly { try? fm.removeItem(at: fresh) } }
        try Shell.check("/bin/cp", ["-c", "-R", copy(appID).path, fresh.path])
        guard fm.fileExists(atPath: place.path) else {
            try fm.moveItem(at: fresh, to: place)
            return
        }
        // An interrupted restore must never leave the current environment missing.
        func swap() throws {
            guard renameatx_np(AT_FDCWD, fresh.path, AT_FDCWD, place.path, UInt32(RENAME_SWAP)) == 0
            else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        try swap()
        stagedOnly = false
        do {
            try fm.trashItem(at: fresh, resultingItemURL: nil)
        } catch {
            try swap()
            stagedOnly = true
            throw error
        }
    }

    public func remove(appID: String) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: folder(appID).path) { try fm.removeItem(at: folder(appID)) }
    }
}

/// Moves a game from one Wine engine to another. Steam has to be closed: its settings are rewritten.
public struct GameMove: Sendable {
    public let paths: Paths
    let steamIsRunning: @Sendable () -> Bool

    public init(paths: Paths = .live) {
        self.init(paths: paths) { SteamInstall(paths: paths).isRunning() }
    }

    init(paths: Paths, steamIsRunning: @escaping @Sendable () -> Bool) {
        self.paths = paths
        self.steamIsRunning = steamIsRunning
    }

    private var config: SteamConfig { SteamConfig(paths: paths, steamIsRunning: steamIsRunning) }

    /// Pins the game to an engine, or with nil lets it follow the default again. The game's Windows environment
    /// is copied first, and its launch options are rewritten for the new engine's layer files.
    public func move(appID: String, to target: EngineSpec?, now: Date = Date()) throws {
        try move(appID: appID, to: target, now: now, backupMade: false)
    }

    func move(appID: String, to target: EngineSpec?, now: Date, backupMade: Bool) throws {
        let store = EngineStore(paths: paths)
        guard !steamIsRunning() else { throw SteamConfigError.steamRunning }
        guard let from = store.engine(for: appID) else { throw EngineStoreError.isTheOnlyOne }
        if let target, !store.isInstalled(target) { throw EngineStoreError.notInstalled(target.title) }
        guard let destination = target ?? store.defaultEngine() else { throw EngineStoreError.isTheOnlyOne }

        if destination != from && !backupMade {
            try EnvironmentCopy(paths: paths).make(appID: appID, from: from, to: destination, now: now)
        }
        try ProfileSteamTool(store: GameProfileStore(paths: paths)).selectEngine(target, effective: destination, for: appID, config: config)
        let existing = config.launchOptions(appID: appID) ?? ""
        let rewritten = GameSettings(parsing: existing).launchOptions(merging: existing, engine: destination)
        if rewritten != existing { try config.setLaunchOptions(appID: appID, rewritten) }
    }

    /// Makes another engine the default. Every game that follows the default moves with it, so each of `games`
    /// that is not pinned gets its copy first and has its launch options rewritten for the new engine.
    public func makeDefault(_ target: EngineSpec, games: [String], now: Date = Date()) throws {
        let store = EngineStore(paths: paths)
        guard !steamIsRunning() else { throw SteamConfigError.steamRunning }
        guard store.isInstalled(target) else { throw EngineStoreError.notInstalled(target.title) }
        guard let from = store.defaultEngine(), from != target else { return }
        for appID in games where store.pin(appID: appID) == nil {
            try EnvironmentCopy(paths: paths).make(appID: appID, from: from, to: target, now: now)
            let existing = config.launchOptions(appID: appID) ?? ""
            let rewritten = GameSettings(parsing: existing).launchOptions(merging: existing, engine: target)
            if rewritten != existing { try config.setLaunchOptions(appID: appID, rewritten) }
        }
        let profileTool = ProfileSteamTool(store: GameProfileStore(paths: paths))
        try store.makeDefault(target)
        let known = Set((try? profileTool.store.catalog.appIDs()) ?? []).union(games)
        for id in known {
            let current = config.compatTool(appID: id)
            guard profileTool.store.hasProfile(id), (profileTool.underlyingTool(current, for: id) ?? "").isEmpty else { continue }
            try profileTool.selectEngine(nil, effective: target, for: id, config: config)
        }
    }

    /// Removes an engine. Games pinned to it go back to the default first, each with its copy.
    public func remove(_ spec: EngineSpec, now: Date = Date()) throws {
        let store = EngineStore(paths: paths)
        let pinned = store.pinnedGames(spec)
        if !pinned.isEmpty {
            guard !steamIsRunning() else { throw SteamConfigError.steamRunning }
            guard store.defaultEngine() != spec else { throw EngineStoreError.isTheDefault(spec.title) }
            for appID in pinned { try move(appID: appID, to: nil, now: now) }
        }
        try store.remove(spec)
    }

    /// Puts back the copy made before the game last moved, and the Wine version it was on then.
    public func restore(appID: String) throws {
        let copies = EnvironmentCopy(paths: paths)
        guard let info = copies.info(appID: appID) else { throw EnvironmentCopyError.noCopy }
        guard !steamIsRunning() else { throw SteamConfigError.steamRunning }
        let store = EngineStore(paths: paths)
        guard let engine = EngineSpec.all.first(where: { $0.wine == info.fromWine }), store.isInstalled(engine) else {
            throw EngineStoreError.notInstalled("Wine \(info.fromWine)")
        }
        try copies.restore(appID: appID)
        try ProfileSteamTool(store: GameProfileStore(paths: paths)).selectEngine(engine == store.defaultEngine() ? nil : engine, effective: engine, for: appID, config: config)
        let existing = config.launchOptions(appID: appID) ?? ""
        let rewritten = GameSettings(parsing: existing).launchOptions(merging: existing, engine: engine)
        if rewritten != existing { try config.setLaunchOptions(appID: appID, rewritten) }
    }
}
