import Foundation

/// One immutable review of a Wine change. Recompute after Steam exits to catch
/// assignments or backups that changed while the sheet was on screen.
public struct WineImpact: Equatable, Sendable {
    public enum Operation: Equatable, Sendable { case remove, makeDefault }
    public enum Assignment: Equatable, Sendable { case followsDefault, pinned, profile }
    public struct Entry: Equatable, Sendable, Identifiable {
        public let id: String
        public let wine: EngineSpec
        public let assignment: Assignment
        public let hasEnvironment: Bool
        public let backup: EnvironmentCopy.Info?

        package init(id: String, wine: EngineSpec, assignment: Assignment, hasEnvironment: Bool,
                     backup: EnvironmentCopy.Info?) {
            self.id = id
            self.wine = wine
            self.assignment = assignment
            self.hasEnvironment = hasEnvironment
            self.backup = backup
        }
    }

    public let operation: Operation
    public let version: EngineSpec
    public let fallback: EngineSpec
    public let entries: [Entry]
    /// An in-memory review for fixtures. Applying any review still rechecks the live assignments.
    package init(operation: Operation, version: EngineSpec, fallback: EngineSpec, entries: [Entry]) {
        self.operation = operation
        self.version = version
        self.fallback = fallback
        self.entries = entries
    }

    public var moving: [Entry] {
        entries.filter { entry in
            switch operation {
            case .remove: return entry.wine == version && entry.assignment != .profile
            case .makeDefault: return entry.assignment == .followsDefault
            }
        }
    }
    public var blocked: [Entry] {
        operation == .remove ? entries.filter { $0.wine == version && $0.assignment == .profile } : []
    }
    public var staying: [Entry] {
        operation == .makeDefault ? entries.filter { $0.assignment != .followsDefault } : []
    }
    public var replacesBackup: Bool {
        blocked.isEmpty && moving.contains { $0.hasEnvironment && $0.backup != nil }
    }
    public var needsSteamClosed: Bool { operation == .makeDefault || !moving.isEmpty }

    /// Include assignments even for games missing from the current user's library.
    static func assignments(paths: Paths, games: [String], pins: [String: String], fallback: EngineSpec)
    -> [(id: String, wine: EngineSpec, kind: Assignment)] {
        let profiles = GameProfileStore(paths: paths)
        let tool = ProfileSteamTool(store: profiles)
        return Set(games).union(pins.keys).sorted().compactMap { id in
            guard let number = UInt64(id), String(number) == id, number != 0 else { return nil }
            let route = pins[id]
            let underlying = tool.underlyingTool(route, for: id)
            let pin = underlying.flatMap(EngineSpec.named(tool:))
            guard pin != nil || (underlying ?? "").isEmpty else { return nil } // A third-party tool.
            let routed = EngineSpec.all.first { "tannin-profiles-" + $0.build == route }
            let wine = pin ?? routed ?? fallback
            if profiles.isEnabled(id),
               let profile = try? profiles.effectiveCatalog(id).load(id), profile.game.engine == wine.build {
                return (id, wine, .profile)
            }
            // A disabled profile can still have a Steam route to a non-default runner.
            return (id, wine, pin == nil && wine == fallback ? .followsDefault : .pinned)
        }
    }

    public static func gameIDs(paths: Paths, games: [String], pins: [String: String], fallback: EngineSpec) -> [EngineSpec: [String]] {
        var result: [EngineSpec: [String]] = [:]
        for entry in assignments(paths: paths, games: games, pins: pins, fallback: fallback) {
            result[entry.wine, default: []].append(entry.id)
        }
        return result
    }

    public init(paths: Paths, operation: Operation, version: EngineSpec, games: [String]) throws {
        let engines = EngineStore(paths: paths)
        guard let fallback = engines.defaultEngine(), fallback != version, engines.isInstalled(version) else {
            throw EngineStoreError.reviewChanged
        }
        let vdf = try VDF.load(paths.steamConfig)
        let pairs = vdf.value(at: SteamConfig.mappingPath)?.pairs ?? []
        var pins = [String: String]()
        for pair in pairs {
            if let value = pair.value["name"]?.string, !value.isEmpty { pins[pair.key] = value }
        }
        let copies = EnvironmentCopy(paths: paths)
        let libraries = SteamInstall(paths: paths).libraries()
        self.operation = operation
        self.version = version
        self.fallback = fallback
        self.entries = Self.assignments(paths: paths, games: games, pins: pins, fallback: fallback).map { id, wine, kind in
            let exists = libraries.contains {
                FileManager.default.fileExists(atPath: $0.appending(path: "steamapps/compatdata/\(id)/pfx").path)
            }
            return Entry(id: id, wine: wine, assignment: kind, hasEnvironment: exists, backup: copies.info(appID: id))
        }
    }

    public func apply(paths: Paths, games: [String]) throws {
        guard self == (try Self(paths: paths, operation: operation, version: version, games: games)) else {
            throw EngineStoreError.reviewChanged
        }
        guard blocked.isEmpty else { throw EngineStoreError.profileRequired(version.title) }
        try GameActivity.current(paths: paths).requireIdle()
        if needsSteamClosed, SteamInstall(paths: paths).isRunning() { throw SteamConfigError.steamRunning }
        let mover = GameMove(paths: paths)
        switch operation {
        case .remove:
            let store = EngineStore(paths: paths)
            guard !moving.isEmpty || store.pinnedGames(version).isEmpty else { throw EngineStoreError.reviewChanged }
            for entry in moving {
                // Unlike a pin, a profile route can have an empty underlying choice.
                // Retire the routing entry too, so Steam never points at a deleted runner.
                if entry.hasEnvironment, store.pin(appID: entry.id) == nil {
                    try EnvironmentCopy(paths: paths).make(appID: entry.id, from: version, to: fallback)
                }
                try mover.move(appID: entry.id, to: nil)
            }
            guard store.pinnedGames(version).isEmpty else { throw EngineStoreError.reviewChanged }
            try store.remove(version)
        case .makeDefault:
            // When an active profile inherits today's default, preserve its required Wine explicitly.
            for entry in entries where entry.assignment == .profile && entry.wine == fallback {
                if EngineStore(paths: paths).pin(appID: entry.id) == nil {
                    try mover.move(appID: entry.id, to: fallback)
                }
            }
            try mover.makeDefault(version, games: moving.map(\.id))
        }
    }
}
