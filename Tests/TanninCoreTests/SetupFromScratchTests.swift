import Foundation
import Testing
@testable import TanninCore

/// The whole of setup short of touching Steam, run for real into a throwaway home folder: engine unpacked,
/// kit downloaded and staged, Valve files placed, ntdll patched from the recipe, runner built with DXMT in it,
/// first without Apple's toolkit, then as Tannin 0.2 left it and brought up to date, then with D3DMetal linked.
///
/// Opt-in, because it downloads and uses about 2 GB of disk for a minute:
///   TANNIN_E2E_SETUP=1 swift test --filter SetupFromScratch
/// The big engine archive and Valve's packages are borrowed from this Mac's own Tannin downloads when they are
/// there, or from the folder named by TANNIN_E2E_DOWNLOADS; the NotProton release is always fetched from the
/// network, so a real download with progress is covered.
@Suite struct SetupFromScratchTests {
    static var isEnabled: Bool { ProcessInfo.processInfo.environment["TANNIN_E2E_SETUP"] == "1" }

    /// A download that is already on this Mac under the name Tannin keeps it by, if there is one.
    static func cached(_ name: String) -> URL? {
        var folders = [Paths().downloads]
        if let extra = ProcessInfo.processInfo.environment["TANNIN_E2E_DOWNLOADS"], !extra.isEmpty {
            folders.insert(URL(fileURLWithPath: extra), at: 0)
        }
        return folders.map { $0.appending(path: name) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Borrows downloads into a throwaway home as clones, so nothing is fetched twice.
    static func borrow(_ names: [String], into paths: Paths) throws {
        try FileManager.default.createDirectory(at: paths.downloads, withIntermediateDirectories: true)
        for name in names {
            guard let cached = cached(name) else { continue }
            try Shell.check("/bin/cp", ["-c", cached.path, paths.downloads.appending(path: name).path])
        }
    }

    @Test(.enabled(if: isEnabled), .timeLimit(.minutes(15)))
    func aBareHomeEndsWithAVerifiedRunner() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appending(path: "tannin-e2e-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Applications/Steam.app"))
        let live = Paths()
        try Self.borrow([EngineSpec.forSetup.pin, Pins.valveLinux, Pins.valveWin64].map(\.name), into: paths)

        let setup = Setup(paths: paths, rosetta: home.appending(path: "no-rosetta"))
        #expect(setup.state(of: .engine) == .ready)
        #expect(setup.state(of: .bridge) == .waiting("Needs Wine first"))

        let log = ProgressLog()
        let context = WorkContext(quiet: true, progress: { log.add($0) })

        try setup.installEngine(context)
        #expect(setup.state(of: .engine) == .done("Wine \(EngineSpec.forSetup.wine)"))
        #expect(setup.state(of: .bridge) == .ready)

        try setup.installBridge(context)
        let broken = Runner(paths: paths, spec: .forSetup).verify().filter { $0.state == .broken }
        #expect(broken.isEmpty, "\(broken)")
        #expect(setup.state(of: .bridge) == .done("NotProton \(Pins.notProtonVersion)"))

        // The NotProton release came over the network: progress was reported along the way and ended in a check.
        let kit = log.all.filter { $0.name == Pins.notProton.name }
        #expect(kit.count > 1)
        #expect(kit.last?.isVerifying == true)
        #expect(kit.last?.received == Pins.notProton.size)

        // Without Apple's toolkit the runner is complete: DXMT answers for both bit widths and nothing is behind.
        let layers = LayerStore(paths: paths, spec: .forSetup)
        let runner = Runner(paths: paths, spec: .forSetup)
        #expect(runner.verify().allSatisfy { $0.state != .broken && $0.state != .attention })
        #expect(layers.isPrepared)
        #expect(layers.runnerHasDXMT(runner.root, arch: "x86_64"))
        #expect(layers.runnerHasDXMT(runner.root, arch: "i386"))
        #expect(InstallRecord.read(paths: paths)?.runners.first?.d3dMetalVersion == nil)
        #expect(InstallRecord.read(paths: paths)?.runners.first?.tannin == TanninVersion.current)
        let upkeep = Upkeep(paths: paths, gameIsRunning: { false })
        #expect(upkeep.plan().isEmpty)
        #expect(setup.isReadyForSteamPlay == false) // Steam is not installed in this home; nothing else is missing.

        // A runner as Tannin 0.2 built it: Wine's own 32-bit ntdll, no DXMT, no layer files. The after-update
        // step finds it, and one run brings it up to date.
        let engine = Engine(paths: paths, spec: .forSetup)
        for arch in ["x86_64", "i386"] { try layers.putWineOwn(into: runner.root, arch: arch) }
        let oldNtdll = runner.root.appending(path: "lib/wine/i386-windows/ntdll.dll")
        try fm.removeItem(at: oldNtdll)
        try fm.copyItem(at: engine.wine.appending(path: "lib/wine/i386-windows/ntdll.dll"), to: oldNtdll)
        try fm.removeItem(at: paths.notproton.appending(path: "bridge/wine/\(EngineSpec.forSetup.build)/i386-windows"))
        try layers.remove()
        try fm.removeItem(at: paths.installRecord)
        #expect(!runner.verify().contains { $0.state == .broken })
        #expect(setup.state(of: .bridge) == .done("NotProton \(Pins.notProtonVersion)"))
        #expect(upkeep.plan() == [.graphicsLayers])
        #expect(throws: UpkeepError.self) { try Upkeep(paths: paths, gameIsRunning: { true }).run(.graphicsLayers) }
        #expect(upkeep.plan() == [.graphicsLayers])
        try upkeep.run(.graphicsLayers)
        #expect(upkeep.plan().isEmpty)
        #expect(runner.verify().allSatisfy { $0.state != .broken && $0.state != .attention })
        #expect(InstallRecord.read(paths: paths) != nil)

        // D3DMetal, from this Mac's already imported copy when there is one. Apple's signature is checked again.
        if let toolkit = GPTK(paths: live).imported().last {
            let store = EngineStore(paths: paths, gameIsRunning: { false }, disposal: .delete)
            let imported = try store.addD3DMetal(from: toolkit.lib.deletingLastPathComponent())
            #expect(imported.version == toolkit.version)
            #expect(store.d3dMetal()?.version == toolkit.version)
            #expect(D3DMetalLink(paths: paths, spec: .forSetup).linkedVersion() == toolkit.version)
            #expect(setup.state(of: .bridge) == .done("NotProton \(Pins.notProtonVersion)"))
            #expect(runner.verify().allSatisfy { $0.state != .broken && $0.state != .attention })
            // D3DMetal takes the 64-bit side; DXMT keeps the 32-bit side.
            #expect(!layers.runnerHasDXMT(runner.root, arch: "x86_64"))
            #expect(layers.runnerHasDXMT(runner.root, arch: "i386"))
            #expect(InstallRecord.read(paths: paths)?.runners.first?.d3dMetalVersion == toolkit.version)
            #expect(upkeep.plan().isEmpty)

            // Removing it leaves a runner that works without it, and no copy for a later rebuild to pick up.
            #expect(throws: EngineStoreError.self) { try EngineStore(paths: paths, gameIsRunning: { true }, disposal: .delete).removeD3DMetal() }
            try store.removeD3DMetal()
            #expect(store.d3dMetal() == nil)
            #expect(D3DMetalLink(paths: paths, spec: .forSetup).linkedVersion() == nil)
            #expect(layers.runnerHasDXMT(runner.root, arch: "x86_64"))
            #expect(runner.verify().allSatisfy { $0.state != .broken && $0.state != .attention })
        }

        // Nothing here went near Steam: it is not installed in this home, so the last step still waits.
        #expect(setup.state(of: .steamPlay) == .waiting("Needs the steps above first"))

        // The other two Wine versions go in beside it, each with its own patch, and none becomes the default.
        try Self.borrow([Pins.engine1119.name, Pins.engine1117.name], into: paths)
        let store = EngineStore(paths: paths, gameIsRunning: { false }, disposal: .delete)
        for spec in [EngineSpec.wine1119, .wine1117] {
            try store.install(spec, context)
            #expect(Runner(paths: paths, spec: spec).verify().allSatisfy { $0.state != .broken && $0.state != .attention }, "\(spec.wine)")
            #expect(!spec.isBehind(paths))
        }
        #expect(store.installed() == EngineSpec.all)
        #expect(store.defaultEngine() == .forSetup)
        #expect(upkeep.plan().isEmpty)
        #expect(InstallRecord.read(paths: paths)?.runners.map(\.engineVersion) == EngineSpec.all.map(\.version))
    }

    /// An install as Tannin 0.7 left it (engine 4.8.3, NotProton 1.2.6, no note of either), then "Update Steam
    /// Play": once with a step made to fail, which has to leave everything as it was, and once for real.
    /// Steam Play is off in this home, so the add-on inside Steam is not part of it.
    ///
    /// Needs the two earlier downloads, which only a Mac that ran an earlier Tannin still has.
    @Test(.enabled(if: isEnabled && cached(Pins.engineDownloadName(version: "4.8.3")) != nil
                    && cached(Pins.notProtonDownloadName(version: Pins.notProtonEarlierVersion)) != nil),
          .timeLimit(.minutes(15)))
    func anEarlierInstallIsBroughtUpToDateAndLeftAloneWhenAStepFails() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appending(path: "tannin-e2e-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Applications/Steam.app"))
        let spec = EngineSpec.wine1119
        let earlierEngine = "4.8.3"
        let earlierKit = Pins.notProtonEarlierVersion
        let context = WorkContext(quiet: true)
        try Self.borrow([Pins.engineDownloadName(version: earlierEngine), Pins.notProtonDownloadName(version: earlierKit),
                         Pins.valveLinux.name, Pins.valveWin64.name, spec.pin.name], into: paths)

        // The earlier install, put together by hand from the earlier downloads.
        let staging = home.appending(path: "staging")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        try fm.createDirectory(at: paths.engines, withIntermediateDirectories: true)
        try Shell.check("/usr/bin/tar", ["-xzf", paths.downloads.appending(path: Pins.engineDownloadName(version: earlierEngine)).path, "-C", staging.path])
        try fm.moveItem(at: staging.appending(path: "Libraries"), to: Engine.root(paths: paths, version: earlierEngine))
        try Shell.check("/usr/bin/ditto", ["-x", "-k", paths.downloads.appending(path: Pins.notProtonDownloadName(version: earlierKit)).path, staging.path])
        let kit = NotProtonKit(paths: paths)
        try fm.createDirectory(at: kit.folder(of: earlierKit), withIntermediateDirectories: true)
        try fm.moveItem(at: staging.appending(path: Pins.notProtonPayloadPath), to: kit.payload(of: earlierKit))
        try kit.stage(version: earlierKit)
        try fm.removeItem(at: kit.versionNote)
        try kit.installValveFiles(context)
        let runner = Runner(paths: paths, spec: spec)
        try runner.build(patch: NtdllPatch(paths: paths, spec: spec))
        try InstallRecord.write(paths: paths)

        func isSound() -> Bool { runner.verify().allSatisfy { $0.state != .broken && $0.state != .attention } }
        func ntdll(_ arch: String) -> String? { try? Hashing.sha256(of: runner.root.appending(path: "lib/wine/\(arch)-windows/ntdll.dll")) }
        func patched(_ version: String, _ arch: String) -> String? { NtdllPatch.pins(version: version).first { $0.arch == arch }?.patchedSHA256 }
        func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }
        let options = GameSettings(layer: .dxmt, frameCap: 60).launchOptions(engine: spec)
        let toolsBefore = try String(contentsOf: runner.toolsFile, encoding: .utf8)

        #expect(spec.versionOnDisk(paths) == earlierEngine)
        #expect(kit.stagedVersion == earlierKit)
        #expect(isSound(), "\(runner.verify())")
        #expect(ntdll("x86_64") == patched(earlierEngine, "x86_64"))
        #expect(ntdll("i386") == patched(earlierEngine, "i386"))
        #expect(InstallRecord.read(paths: paths)?.shared.bridgeVersion == earlierKit)
        let upkeep = Upkeep(paths: paths, gameIsRunning: { false }, disposal: .delete)
        #expect(upkeep.plan() == [.steamPlay])
        #expect(upkeep.steamPlayDownloadBytes() == Pins.notProton.size) // the engine was borrowed, the bridge is fetched

        // A step that fails late: a file sits where the new patched ntdll has to go, so the runner cannot be built.
        let blockedFolder = NtdllPatch.folder(paths: paths, version: spec.version)
        try Data().write(to: blockedFolder)
        #expect(throws: (any Error).self) { try upkeep.run(.steamPlay, context) }
        #expect(spec.versionOnDisk(paths) == earlierEngine)
        #expect(kit.stagedVersion == earlierKit)
        #expect(!exists(kit.versionNote))
        #expect(isSound(), "\(runner.verify())")
        #expect(ntdll("x86_64") == patched(earlierEngine, "x86_64"))
        #expect(ntdll("i386") == patched(earlierEngine, "i386"))
        #expect(LayerStore(paths: paths, spec: spec).isPrepared)
        #expect(!exists(Engine.root(paths: paths, version: spec.version)))
        #expect(!exists(paths.notproton.appending(path: ".before-update")))
        #expect(try String(contentsOf: runner.toolsFile, encoding: .utf8) == toolsBefore)
        #expect(upkeep.plan() == [.steamPlay])

        // Recovery puts the original obstruction back. Remove the injected fault before retrying.
        #expect(try Data(contentsOf: blockedFolder).isEmpty)
        try fm.removeItem(at: blockedFolder)
        try upkeep.run(.steamPlay, context)
        #expect(spec.versionOnDisk(paths) == spec.version)
        #expect(kit.stagedVersion == Pins.notProtonVersion)
        #expect(isSound(), "\(runner.verify())")
        #expect(ntdll("x86_64") == patched(spec.version, "x86_64"))
        #expect(ntdll("i386") == patched(spec.version, "i386"))
        #expect(LayerStore(paths: paths, spec: spec).isPrepared)
        #expect(try String(contentsOf: LayerStore(paths: paths, spec: spec).variantsFile, encoding: .utf8).contains("winecx-\(spec.version)"))
        let record = try #require(InstallRecord.read(paths: paths))
        #expect(record.shared.bridgeVersion == Pins.notProtonVersion)
        #expect(record.shared.addonVersion == nil)
        #expect(record.runners.map(\.engineVersion) == [spec.version])
        #expect(upkeep.plan().isEmpty)
        // The names Steam and each game's launch options go by are the same as before.
        #expect(try String(contentsOf: runner.toolsFile, encoding: .utf8) == toolsBefore)
        #expect(GameSettings(layer: .dxmt, frameCap: 60).launchOptions(engine: spec) == options)
        // Nothing of the earlier releases is left.
        for gone in [Engine.root(paths: paths, version: earlierEngine), NtdllPatch.folder(paths: paths, version: earlierEngine),
                     LayerStore.root(paths: paths, version: earlierEngine), kit.folder(of: earlierKit),
                     paths.downloads.appending(path: Pins.engineDownloadName(version: earlierEngine)),
                     paths.downloads.appending(path: Pins.notProtonDownloadName(version: earlierKit)),
                     paths.notproton.appending(path: ".before-update")] {
            #expect(!exists(gone), "\(gone.lastPathComponent)")
        }
    }

    /// This Mac's own install, copied into a throwaway home together with its Steam.app, then "Update Steam
    /// Play" pressed on the copy: the rehearsal for pressing it on the real one. Everything is cloned, so it
    /// takes little disk. The real install and the real Steam.app are only read, and are checked to be
    /// unchanged at the end.
    ///
    /// Runs only while this Mac's install is behind and has Steam Play on; afterwards there is nothing to rehearse.
    @Test(.enabled(if: isEnabled && SteamAddon(paths: Paths()).state() == .on
                    && Upkeep(paths: Paths(), gameIsRunning: { false }).steamPlayIsBehind),
          .timeLimit(.minutes(15)))
    func aCopyOfThisMacsInstallIsUpdatedTogetherWithItsSteam() throws {
        let fm = FileManager.default
        let real = Paths()
        let home = fm.temporaryDirectory.appending(path: "tannin-e2e-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Applications/Steam.app"))
        try fm.createDirectory(at: paths.appSupport, withIntermediateDirectories: true)
        try fm.createDirectory(at: paths.steamApp.deletingLastPathComponent(), withIntermediateDirectories: true)
        for (from, to) in [(real.tannin, paths.tannin), (real.notproton, paths.notproton), (real.steamApp, paths.steamApp)] {
            try Shell.check("/bin/cp", ["-c", "-R", from.path, to.path])
        }
        // The copy of Steam is told to load the copy's add-on, as the real Steam loads the real one.
        let addon = SteamAddon(paths: paths)
        let plist = try Data(contentsOf: paths.steamInfoPlist)
        try SteamAddon.plist(plist, loading: addon.installedLibrary.path).write(to: paths.steamInfoPlist)
        try Self.borrow(EngineSpec.all.map(\.pin.name) + [Pins.notProton.name], into: paths)

        func hash(_ url: URL) -> String? { try? Hashing.sha256(of: url) }
        let realAddon = SteamAddon(paths: real)
        let previousAddon = realAddon.installedVersion()
        let realBefore = [hash(realAddon.installedLibrary), hash(real.steamInfoPlist), hash(real.installRecord),
                          hash(real.notproton.appending(path: "tools")), hash(real.notproton.appending(path: "bridge/steam.exe"))]
        let store = EngineStore(paths: paths, gameIsRunning: { false }, disposal: .delete)
        let engines = store.installed()
        let defaultBefore = store.defaultEngine()
        let d3dMetalBefore = engines.map { D3DMetalLink(paths: paths, spec: $0).linkedVersion() }
        let addonBefore = hash(addon.installedLibrary)
        let toolsBefore = try String(contentsOf: paths.notproton.appending(path: "tools"), encoding: .utf8)

        #expect(!engines.isEmpty)
        #expect(addon.state() == .on)
        #expect(addon.installedVersion() == previousAddon)
        let upkeep = Upkeep(paths: paths, gameIsRunning: { false }, disposal: .delete)
        #expect(upkeep.plan() == [.steamPlay])

        try upkeep.run(.steamPlay, WorkContext(quiet: true))

        #expect(upkeep.plan().isEmpty)
        #expect(store.installed() == engines)
        #expect(store.defaultEngine() == defaultBefore)
        #expect(try String(contentsOf: paths.notproton.appending(path: "tools"), encoding: .utf8) == toolsBefore)
        for spec in engines {
            #expect(!spec.isBehind(paths), "\(spec.wine)")
            let checks = Runner(paths: paths, spec: spec).verify()
            #expect(checks.allSatisfy { $0.state != .broken && $0.state != .attention }, "\(spec.wine): \(checks)")
        }
        // D3DMetal is back in every runner it was in.
        #expect(engines.map { D3DMetalLink(paths: paths, spec: $0).linkedVersion() } == d3dMetalBefore)
        // The bridge and the add-on inside the copy of Steam are the new release, and that Steam is signed again.
        let kit = NotProtonKit(paths: paths)
        #expect(kit.stagedVersion == Pins.notProtonVersion)
        #expect(addon.state() == .on)
        #expect(addon.installedVersion() == Pins.notProtonVersion)
        #expect(hash(addon.installedLibrary) != addonBefore)
        #expect(SteamInstall(paths: paths).signature().valid)
        let record = try #require(InstallRecord.read(paths: paths))
        #expect(record.shared == .init(bridgeVersion: Pins.notProtonVersion, addonVersion: Pins.notProtonVersion))
        #expect(record.runners.map(\.engineVersion) == engines.map(\.version))
        // The real install was only read.
        #expect(realBefore == [hash(realAddon.installedLibrary), hash(real.steamInfoPlist), hash(real.installRecord),
                               hash(real.notproton.appending(path: "tools")), hash(real.notproton.appending(path: "bridge/steam.exe"))])
        #expect(realAddon.installedVersion() == previousAddon)
    }
}
