import Foundation

public enum UpkeepError: Error, CustomStringConvertible {
    case gameRunning

    public var description: String {
        switch self {
        case .gameRunning: return "Quit the Windows game that’s running, then try again."
        }
    }
}

/// Whether a Windows game is running. What it runs from must not be changed underneath it.
public enum WindowsGames {
    public static func anyRunning(paths: Paths = .live) -> Bool {
        // A game runs from the add-on's per-game copy of the runner, or from the runner itself.
        let folders = [paths.notproton.appending(path: "launchers").path, paths.notproton.appending(path: "runners").path]
        return (try? Shell.run("/usr/bin/pgrep", ["-f", folders.joined(separator: "|")]))?.ok ?? false
    }
}

/// Brings what an earlier Tannin installed up to what this one expects, after Tannin has updated itself.
/// Nothing here runs by itself: `plan()` only looks, and each item is done when the user asks for it.
public struct Upkeep: Sendable {
    public enum Item: String, Sendable, CaseIterable, Identifiable {
        /// The Steam bridge, the add-on inside Steam or a Wine engine is an earlier release than this Tannin
        /// installs. One action brings all three up to date, so they are never mixed.
        case steamPlay
        /// The runner was built by Tannin 0.2: no DXMT in it, no per-game layer files, no 32-bit Steam bridge.
        case graphicsLayers
        case gameProfiles

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .steamPlay: "Update Steam Play"
            case .gameProfiles: "Add game profiles"
            case .graphicsLayers: "Add the new renderers"
            }
        }

        public var detail: String {
            switch self {
            case .steamPlay:
                "Updates the Steam bridge and Wine. Steam quits during the update, and macOS asks for Steam’s permissions again."
            case .gameProfiles: "Steam quits while Tannin registers the game profiles."
            case .graphicsLayers:
                "Adds DXMT, Steam support for 32-bit games, and a renderer choice for each game. This doesn’t download anything or change Steam."
            }
        }

        public var action: String {
            switch self {
            case .steamPlay: "Update"
            case .graphicsLayers, .gameProfiles: "Add"
            }
        }

        /// Whether Steam has to be closed while this is done.
        public var needsSteamClosed: Bool {
            switch self {
            case .steamPlay, .gameProfiles: true
            case .graphicsLayers: false
            }
        }
    }

    public let paths: Paths
    let gameIsRunning: @Sendable () -> Bool
    let disposal: Disposal

    public init(paths: Paths = .live) {
        self.init(paths: paths, gameIsRunning: { WindowsGames.anyRunning(paths: paths) }, disposal: .trash)
    }

    init(paths: Paths, gameIsRunning: @escaping @Sendable () -> Bool, disposal: Disposal = .delete) {
        self.paths = paths
        self.gameIsRunning = gameIsRunning
        self.disposal = disposal
    }

    /// What is behind. Empty when there is nothing to do, and when nothing has been installed at all
    /// (that is first-run setup's business, not this).
    public func plan() -> [Item] {
        let store = EngineStore(paths: paths)
        let main = store.main()
        let runner = Runner(paths: paths, spec: main)
        guard Engine(paths: paths, spec: main).isInstalled, runner.exists else { return [] }
        // Updating Steam Play builds every runner again, which covers what Tannin 0.2 left out as well.
        if steamPlayIsBehind { return [.steamPlay] }
        let checks = runner.verify()
        // A runner with something broken needs setup's Steam bridge step, which rebuilds it in full.
        guard !checks.contains(where: { $0.state == .broken }) else { return [] }
        let behind = checks.contains { $0.state == .attention && ($0.name == Runner.layersCheck || $0.name.hasPrefix("ntdll")) }
        var items: [Item] = behind ? [.graphicsLayers] : []
        if ProfileSteamTool.catalogNeedsInstall(store: GameProfileStore(paths: paths)) { items.append(.gameProfiles) }
        return items
    }

    /// True when the staged bridge, the add-on inside Steam, or an installed engine is an earlier release.
    var steamPlayIsBehind: Bool {
        let kit = NotProtonKit(paths: paths)
        if kit.stagedVersion != nil, kit.isBehind { return true }
        if let addon = SteamAddon(paths: paths).installedVersion(), addon != Pins.notProtonVersion { return true }
        return EngineStore(paths: paths).installed().contains { $0.isBehind(paths) }
    }

    /// How much "Update Steam Play" still has to download on this Mac.
    public func steamPlayDownloadBytes() -> Int64 {
        let fm = FileManager.default
        var pins: [Pin] = []
        if NotProtonKit(paths: paths).isBehind { pins.append(Pins.notProton) }
        pins += EngineStore(paths: paths).installed().filter { $0.isBehind(paths) }.map(\.pin)
        return pins.filter { !fm.fileExists(atPath: paths.downloads.appending(path: $0.name).path) }
            .reduce(0) { $0 + ($1.size ?? 0) }
    }

    /// Does one item. On failure everything is left as it was.
    public func run(_ item: Item, _ context: WorkContext = WorkContext(quiet: true)) throws {
        guard !gameIsRunning() else { throw UpkeepError.gameRunning }
        switch item {
        case .steamPlay: try updateSteamPlay(context)
        case .graphicsLayers: try rebuildRunner()
        case .gameProfiles:
            let wasRunning = SteamInstall(paths: paths).isRunning()
            try SteamAddon(paths: paths).stopSteam()
            defer { if wasRunning { try? SteamLauncher(paths: paths).openSteam() } }
            try ProfileSteamTool.installCatalog(store: GameProfileStore(paths: paths))
        }
    }

    // MARK: Update Steam Play

    /// Moves the Steam bridge, every runner and the add-on inside Steam to the releases this Tannin installs.
    ///
    /// The downloads come first, so a failed download changes nothing. What is replaced is kept until the new
    /// parts have passed their checks and is put back if anything fails. The earlier releases then go to the Trash.
    private func updateSteamPlay(_ context: WorkContext) throws {
        let fm = FileManager.default
        let kit = NotProtonKit(paths: paths)
        let addon = SteamAddon(paths: paths)
        let store = EngineStore(paths: paths)
        let engines = store.installed()
        let enginesBehind = engines.filter { $0.isBehind(paths) }
        let earlierEngines = enginesBehind.map { ($0, $0.versionOnDisk(paths)) }
        let earlierKit = kit.isBehind ? kit.version : nil
        let steamPlayIsOn = addon.state() == .on

        // Asked before anything changes: without it the add-on could not follow the bridge.
        if steamPlayIsOn { try addon.checkCanChangeSteam() }

        let downloader = Downloader(paths: paths)
        if earlierKit != nil { _ = try downloader.fetch(Pins.notProton, context) }
        for spec in enginesBehind { _ = try downloader.fetch(spec.pin, context) }
        try context.cancellation?.check()

        if steamPlayIsOn { try addon.stopSteam() }
        guard !gameIsRunning() else { throw UpkeepError.gameRunning }

        // Keep what is about to be replaced. Clones, so this takes no time and almost no disk.
        let kept = paths.notproton.appending(path: ".before-update")
        try? fm.removeItem(at: kept)
        try fm.createDirectory(at: kept, withIntermediateDirectories: true)
        var replaced = NotProtonKit.stagedItems + ["tools", "variants", "plugins"]
        replaced += engines.map { "runners/crossover-\($0.build)" }
        replaced += engines.map { Runner(paths: paths, spec: $0).defaultsFile.lastPathComponent }
        replaced = replaced.filter { fm.fileExists(atPath: paths.notproton.appending(path: $0).path) }
        for item in replaced {
            let copy = kept.appending(path: item)
            try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Shell.check("/bin/cp", ["-c", "-R", paths.notproton.appending(path: item).path, copy.path])
        }
        let keptNote = try? Data(contentsOf: kit.versionNote)

        do {
            try kit.unpackCurrent(context)
            try kit.stage(version: Pins.notProtonVersion)
            for spec in enginesBehind { try Engine(paths: paths, spec: spec).installCurrent(context) }
            try context.cancellation?.check()
            let toolkit = try? GPTK(paths: paths).current()
            for spec in engines {
                let runner = Runner(paths: paths, spec: spec)
                try runner.build(patch: NtdllPatch(paths: paths, spec: spec))
                if let toolkit { try D3DMetalLink(paths: paths, spec: spec).link(toolkit) }
                if let broken = runner.verify().first(where: { $0.state == .broken }) {
                    throw RunnerError.kitIncomplete(["\(broken.name): \(broken.detail)"])
                }
            }
            // Last, because it is the one step that cannot be put back from a copy: Steam is signed again.
            if steamPlayIsOn { try addon.enable() }
        } catch {
            // Back to the earlier releases: their engines and layer files were never touched.
            for spec in enginesBehind {
                try? fm.removeItem(at: Engine.root(paths: paths, version: spec.version))
                try? fm.removeItem(at: NtdllPatch.folder(paths: paths, version: spec.version))
                try? fm.removeItem(at: LayerStore.root(paths: paths, version: spec.version))
            }
            for item in replaced {
                let live = paths.notproton.appending(path: item)
                try? fm.removeItem(at: live)
                try? fm.moveItem(at: kept.appending(path: item), to: live)
            }
            if earlierKit != nil {
                if let keptNote { try? keptNote.write(to: kit.versionNote) } else { try? fm.removeItem(at: kit.versionNote) }
                try? fm.removeItem(at: kit.folder(of: Pins.notProtonVersion))
            }
            try? fm.removeItem(at: kept)
            throw error
        }

        try? fm.removeItem(at: kept)
        try InstallRecord.write(paths: paths)

        // The earlier releases are no longer used by anything. Losing one of these to an error changes nothing.
        var retired: [URL] = []
        for (_, version) in earlierEngines {
            retired += [
                Engine.root(paths: paths, version: version),
                NtdllPatch.folder(paths: paths, version: version),
                LayerStore.root(paths: paths, version: version),
                paths.downloads.appending(path: Pins.engineDownloadName(version: version)),
            ]
        }
        if let earlierKit {
            retired += [kit.folder(of: earlierKit), paths.downloads.appending(path: Pins.notProtonDownloadName(version: earlierKit))]
        }
        for url in retired where fm.fileExists(atPath: url.path) { try? disposal.run(url) }
    }

    // MARK: Renderers for an install made by Tannin 0.2

    /// Builds the runner again from the engine and the staged bridge, keeping the old one until the new one
    /// has passed its checks.
    private func rebuildRunner() throws {
        let fm = FileManager.default
        let spec = EngineStore(paths: paths).main()
        let runner = Runner(paths: paths, spec: spec)
        let kept = runner.root.deletingLastPathComponent().appendingPathExtension("before-upkeep")
        try? fm.removeItem(at: kept)
        try Shell.check("/bin/cp", ["-c", "-R", runner.root.deletingLastPathComponent().path, kept.path])
        do {
            try runner.build(patch: NtdllPatch(paths: paths, spec: spec))
            if let toolkit = try? GPTK(paths: paths).current() { try D3DMetalLink(paths: paths, spec: spec).link(toolkit) }
            let broken = runner.verify().filter { $0.state == .broken }
            if let first = broken.first { throw RunnerError.kitIncomplete(["\(first.name): \(first.detail)"]) }
            try InstallRecord.write(paths: paths)
            try? fm.removeItem(at: kept)
        } catch {
            // Put the old runner back exactly as it was.
            try? fm.removeItem(at: runner.root.deletingLastPathComponent())
            try? fm.moveItem(at: kept, to: runner.root.deletingLastPathComponent())
            // The layer files were written for the new runner. Without DXMT in the old one they have no use.
            let layers = LayerStore(paths: paths, spec: spec)
            if layers.runnerHasDXMT(runner.root, arch: "i386") { try? layers.prepare() } else { try? layers.remove() }
            throw error
        }
    }
}
