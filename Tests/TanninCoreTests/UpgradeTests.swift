import Foundation
import Testing
@testable import TanninCore

/// A throwaway home with made-up engines: just the files that make an engine count as unpacked, and for
/// `built` ones a runner folder and a line in the add-on's list, in the order given.
private struct Home {
    let paths: Paths
    private let fm = FileManager.default

    init() {
        let home = FileManager.default.temporaryDirectory.appending(path: "tannin-upgrade-\(UUID().uuidString)")
        paths = Paths(home: home, steamApp: home.appending(path: "Applications/Steam.app"))
    }

    func remove() { try? fm.removeItem(at: paths.home) }

    /// Unpacks a made-up engine release, e.g. "4.8.3".
    func unpack(_ version: String) throws {
        for file in Engine.requiredFiles {
            let url = paths.engines.appending(path: "winecx-\(version)/Wine").appending(path: file)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(version.utf8).write(to: url)
        }
    }

    func build(_ spec: EngineSpec) throws {
        let runner = Runner(paths: paths, spec: spec)
        try fm.createDirectory(at: runner.root.appending(path: "lib/wine"), withIntermediateDirectories: true)
        try runner.writeToolsLine()
    }

    /// Stages a made-up Steam bridge the way Tannin up to 0.7 left it: the release unpacked, the bridge in the
    /// add-on's folder, and no note of the version.
    func stageEarlierKit() throws {
        let kit = NotProtonKit(paths: paths)
        let payload = kit.payload(of: Pins.notProtonEarlierVersion)
        try fm.createDirectory(at: payload, withIntermediateDirectories: true)
        try Data().write(to: payload.appending(path: "notproton.dylib"))
        try fm.createDirectory(at: kit.bridge, withIntermediateDirectories: true)
        try Data().write(to: kit.bridge.appending(path: "steam.exe"))
    }

    func noteStagedKit(_ version: String) throws {
        let kit = NotProtonKit(paths: paths)
        try fm.createDirectory(at: paths.kit, withIntermediateDirectories: true)
        try version.write(to: kit.versionNote, atomically: true, encoding: .utf8)
    }

    /// A made-up Steam.app that is told to load Tannin's add-on.
    func addSteamPlay() throws {
        try fm.createDirectory(at: paths.steamMacOS, withIntermediateDirectories: true)
        try Data().write(to: paths.steamMacOS.appending(path: "steam_osx"))
        let plist: [String: Any] = ["LSEnvironment": ["DYLD_INSERT_LIBRARIES": SteamAddon(paths: paths).installedLibrary.path]]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: paths.steamInfoPlist)
    }
}

@Suite struct EngineReleaseTests {
    @Test func anEarlierReleaseIsUsedUntilTheNewOneIsThere() throws {
        let home = Home()
        defer { home.remove() }
        let paths = home.paths
        let spec = EngineSpec.wine1119

        // Nothing unpacked: everything points at the release Tannin installs now.
        #expect(spec.versionOnDisk(paths) == spec.version)
        #expect(!spec.isBehind(paths))
        #expect(!Engine(paths: paths, spec: spec).isInstalled)

        // What Tannin up to 0.7 installed.
        try home.unpack("4.8.3")
        #expect(spec.versionOnDisk(paths) == "4.8.3")
        #expect(spec.isBehind(paths))
        #expect(Engine(paths: paths, spec: spec).isInstalled)
        #expect(Engine(paths: paths, spec: spec).root.lastPathComponent == "winecx-4.8.3")
        #expect(LayerStore(paths: paths, spec: spec).root.lastPathComponent == "winecx-4.8.3")
        #expect(NtdllPatch(paths: paths, spec: spec).output(arch: "i386").path.contains("/patched-4.8.3/"))
        #expect(NtdllPatch(paths: paths, spec: spec).pins == NtdllPatch.pins(version: "4.8.3"))
        #expect(InstallRecord.current(paths: paths) == nil)

        // The new release beside it takes over at once.
        try home.unpack(spec.version)
        #expect(spec.versionOnDisk(paths) == spec.version)
        #expect(!spec.isBehind(paths))
        #expect(Engine(paths: paths, spec: spec).root.lastPathComponent == "winecx-\(spec.version)")
        #expect(NtdllPatch(paths: paths, spec: spec).pins == NtdllPatch.pins(for: spec))
    }

    @Test func wine1117MaintenanceOnlyDownloadsForAnOlderInstallation() throws {
        let home = Home()
        defer { home.remove() }
        let upkeep = Upkeep(paths: home.paths, gameIsRunning: { false })
        #expect(upkeep.steamPlayDownloadBytes() == 0)
        try home.unpack("4.7.3")
        try home.build(.wine1117)
        #expect(EngineSpec.wine1117.versionOnDisk(home.paths) == "4.7.3")
        #expect(upkeep.steamPlayDownloadBytes() == Pins.engine1117.size)
        try home.unpack("4.7.4")
        #expect(upkeep.steamPlayDownloadBytes() == 0)
        #expect(EngineStore(paths: home.paths).defaultEngine() == .wine1117)
        for pin in NtdllPatch.pins(for: .wine1117) {
            #expect(NtdllRecipe.all.contains { $0.cleanSHA256 == pin.cleanSHA256 && $0.patchedSHA256 == pin.patchedSHA256 })
        }
    }

    @Test func wine1123MovesFromItsFirstBuildToTheCurrentOne() throws {
        let home = Home()
        defer { home.remove() }
        let upkeep = Upkeep(paths: home.paths, gameIsRunning: { false })
        try home.unpack("4.9.0")
        try home.build(.wine1123)
        #expect(EngineSpec.wine1123.isBehind(home.paths))
        #expect(NtdllPatch(paths: home.paths, spec: .wine1123).pins == NtdllPatch.pins(version: "4.9.0"))
        #expect(upkeep.steamPlayDownloadBytes() == Pins.engine1123.size)
        #expect(upkeep.plan() == [.steamPlay])
        try home.unpack("4.9.1")
        #expect(!EngineSpec.wine1123.isBehind(home.paths))
        #expect(upkeep.steamPlayDownloadBytes() == 0)
    }

    @Test func restagingTheReleaseBeforeThisOneKeepsItsHelpers() throws {
        let home = Home()
        defer { home.remove() }
        let kit = NotProtonKit(paths: home.paths)
        let payload = kit.payload(of: "1.3.0")
        let fm = FileManager.default
        let files = NotProtonKit.bridgeMap.map(\.source) + ["notproton.dylib", "overlay-shim.dylib", "iconmaker", "appinfo", "signatures/macos.arm64/1.json"]
        for file in files + NotProtonKit.currentHelpers {
            let url = payload.appending(path: file)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(file.utf8).write(to: url)
        }
        try kit.stage(version: "1.3.0")
        for name in NotProtonKit.currentHelpers {
            #expect(fm.fileExists(atPath: home.paths.notproton.appending(path: name).path))
        }
        #expect(kit.isBehind)
        // A release from before the helpers existed stages without them.
        for name in NotProtonKit.currentHelpers {
            try fm.removeItem(at: payload.appending(path: name))
            try fm.removeItem(at: home.paths.notproton.appending(path: name))
        }
        try kit.stage(version: "1.3.0")
    }

    @Test func everyReleaseAnInstallCanBeOnHasItsPatch() {
        for spec in EngineSpec.all {
            for version in [spec.version] + spec.earlierVersions {
                #expect(NtdllPatch.pins(version: version).map(\.arch).sorted() == ["i386", "x86_64"], "\(version)")
            }
        }
        #expect(NtdllPatch.pins(version: "0.0.0").isEmpty)
    }

    @Test func theRecordNamesTheReleaseThatIsOnDisk() throws {
        let home = Home()
        defer { home.remove() }
        try home.unpack("4.8.3")
        try home.build(.wine1119)
        let record = try #require(InstallRecord.current(paths: home.paths))
        #expect(record.runners.map(\.engineVersion) == ["4.8.3"])
        #expect(record.runners.map(\.wineVersion) == ["11.19"])
        #expect(record.shared.addonVersion == nil)
    }

    @Test func setupInstallsWine1123AndAnExistingInstallKeepsItsOwn() throws {
        #expect(EngineSpec.forSetup == .wine1123)
        #expect(EngineSpec.all.map(\.wine) == ["11.23", "11.19", "11.17"])
        #expect(Setup.downloads(for: .engine) == [Pins.engine1123])

        let fresh = Home()
        defer { fresh.remove() }
        #expect(EngineStore(paths: fresh.paths).main() == .wine1123)

        // An engine that is unpacked but has no runner yet is what setup carries on with.
        let interrupted = Home()
        defer { interrupted.remove() }
        try interrupted.unpack("4.8.3")
        #expect(EngineStore(paths: interrupted.paths).main() == .wine1119)
        let setup = Setup(paths: interrupted.paths, rosetta: interrupted.paths.home.appending(path: "no-rosetta"))
        #expect(setup.state(of: .engine) == .done("Wine 11.19"))

        // With runners built, the first one in the add-on's list is the one.
        let existing = Home()
        defer { existing.remove() }
        try existing.unpack("4.8.3")
        try existing.build(.wine1119)
        try existing.unpack(EngineSpec.wine1123.version)
        try existing.build(.wine1123)
        #expect(EngineStore(paths: existing.paths).main() == .wine1119)
        #expect(EngineStore(paths: existing.paths).installed() == [.wine1123, .wine1119])
    }

    @Test func anyVersionButTheDefaultOrTheOnlyOneCanBeRemoved() throws {
        // Wine 11.23 is what setup installs, and it can still go once another version is the default.
        let home = Home()
        defer { home.remove() }
        try home.unpack(EngineSpec.wine1119.version)
        try home.build(.wine1119)
        try home.unpack(EngineSpec.wine1123.version)
        try home.build(.wine1123)
        let store = EngineStore(paths: home.paths, gameIsRunning: { false }, disposal: .delete)
        #expect(store.defaultEngine() == .wine1119)
        #expect(throws: EngineStoreError.self) { try store.remove(.wine1119) }
        try store.remove(.wine1123)
        #expect(store.installed() == [.wine1119])
        #expect(!FileManager.default.fileExists(atPath: Engine.root(paths: home.paths, version: EngineSpec.wine1123.version).path))
        #expect(throws: EngineStoreError.self) { try store.remove(.wine1119) }
    }
}

@Suite struct SteamPlayRecoveryTests {
    @Test func interruptedUpdateRestoresTheDriverAndRemovesNewSharedFiles() throws {
        let home = Home()
        defer { home.remove() }
        let paths = home.paths
        let fm = FileManager.default
        let tool = ProfileSteamTool(store: GameProfileStore(paths: paths), spec: .wine1123)
        try fm.createDirectory(at: tool.directory, withIntermediateDirectories: true)
        let driver = tool.directory.appending(path: "profile-driver")
        try Data("old driver".utf8).write(to: driver)
        try fm.createDirectory(at: paths.notproton, withIntermediateDirectories: true)
        let helper = paths.notproton.appending(path: "ownlaunch")
        let config = paths.steamConfig
        try fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("player mappings".utf8).write(to: config)
        try SteamPlayBackup(paths: paths).save(engines: [.wine1123], updating: [], addonEnabled: false)
        try Data("new driver".utf8).write(to: driver)
        try Data().write(to: helper)
        #expect(Upkeep(paths: paths, gameIsRunning: { false }).plan() == [.steamPlay])
        #expect(throws: UpkeepError.self) { try Upkeep(paths: paths, gameIsRunning: { true }).run(.steamPlay) }
        let recovery = SteamPlayBackup(paths: paths)
        try recovery.restore()
        #expect(!recovery.exists)
        #expect(try String(contentsOf: driver, encoding: .utf8) == "old driver")
        #expect(!fm.fileExists(atPath: helper.path))
        #expect(try String(contentsOf: config, encoding: .utf8) == "player mappings")
    }
}

@Suite struct ProfileSetupUpgradeTests {
    private let id = "1174180"

    @Test func missingEngineIsAReadOnlyGameSpecificOffer() throws {
        let home = Home()
        defer { home.remove() }
        let paths = home.paths
        try home.unpack(EngineSpec.wine1119.version)
        try home.build(.wine1119)
        try home.addSteamPlay()
        try home.noteStagedKit(Pins.notProtonVersion)
        try ProfileAuthoring.write(Data(Pins.notProtonVersion.utf8), to: SteamAddon(paths: paths).versionNote)
        try ProfileAuthoring.write(Data(), to: NotProtonKit(paths: paths).payload.appending(path: "run"))
        let setup = ProfileSetup(store: GameProfileStore(paths: paths))
        let length = try #require(EngineSpec.wine1123.pin.size)
        #expect(setup.inspect([id, "3722330"]) == [id: .install(.wine1123, bytes: length)])
        let archive = Downloader(paths: paths).destination(for: EngineSpec.wine1123.pin)
        try ProfileAuthoring.write(Data(repeating: 1, count: 100), to: archive.appendingPathExtension("part"))
        #expect(setup.inspect([id])[id] == .install(.wine1123, bytes: length - 100))
        #expect(!FileManager.default.fileExists(atPath: setup.store.root.path))
        #expect(EngineStore(paths: paths).defaultEngine() == .wine1119)
        #expect(!ProfileSteamTool.catalogNeedsInstall(store: setup.store))
        try setup.store.setEnabled(false, for: id)
        #expect(setup.inspect([id])[id] == .off)
        try setup.store.setEnabled(true, for: id)
        try home.noteStagedKit(Pins.notProtonEarlierVersion)
        guard case .blocked = setup.inspect([id])[id] else { Issue.record("An outdated bridge needs shared upkeep."); return }
    }

    @Test func pendingCheckpointOffersTheRemainingStepAfterRelaunch() throws {
        let home = Home()
        defer { home.remove() }
        let setup = ProfileSetup(store: GameProfileStore(paths: home.paths))
        let file = setup.store.root.appending(path: "setup/\(id).json")
        var checkpoint = ProfileSetup.Checkpoint(restart: true)
        try ProfileAuthoring.write(checkpoint, to: file)
        #expect(setup.inspect([id])[id] == .recover)
        checkpoint.finished = true
        try ProfileAuthoring.write(checkpoint, to: file)
        #expect(setup.inspect([id])[id] == .reopen)
        checkpoint.restart = false
        try ProfileAuthoring.write(checkpoint, to: file)
        #expect(setup.inspect([id])[id] == .recover)
        checkpoint.updatingProfile = true
        checkpoint.finished = false
        try ProfileAuthoring.write(checkpoint, to: file)
        #expect(setup.inspect([id])[id] == .update)
        try setup.store.setEnabled(false, for: id)
        #expect(setup.inspect([id])[id] == .off)
    }

    @Test func recoveryRestoresExactGameSettingsAndLeavesOtherGamesAlone() throws {
        let home = Home()
        defer { home.remove() }
        let paths = home.paths
        let store = GameProfileStore(paths: paths)
        let setup = ProfileSetup(store: store)
        let tool = ProfileSteamTool(store: store)
        let config = SteamConfig(paths: paths, steamIsRunning: { false })
        let local = paths.steamData.appending(path: "userdata/1/config/localconfig.vdf")
        try ProfileAuthoring.write(Data(), to: local)
        try ProfileAuthoring.write(Data(), to: paths.steamConfig)
        try config.setCompatTool(appID: "10", tool: EngineSpec.wine1119.toolName)
        try config.setLaunchOptions(appID: "11", "keep")
        try config.setCompatTool(appID: id, tool: EngineSpec.wine1119.toolName)
        try config.edit(paths.steamConfig) { $0.set(.string("custom"), at: SteamConfig.mappingPath + [id, "config"]) }
        try config.setLaunchOptions(appID: id, "player options")
        let original = try VDF.load(paths.steamConfig)
        let originalLocal = try VDF.load(local)
        var saved = ProfileSetup.Checkpoint(restart: false)
        try setup.capture(&saved, id: id, tool: tool, config: config)
        try config.setCompatTool(appID: id, tool: tool.name)
        try config.setLaunchOptions(appID: id, "changed")
        try ProfileAuthoring.write("temporary", to: tool.record(id))
        try setup.restore(saved, id: id, tool: tool, config: config)
        #expect(try VDF.load(paths.steamConfig) == original)
        #expect(try VDF.load(local) == originalLocal)
        #expect(!FileManager.default.fileExists(atPath: tool.record(id).path))
        try config.setCompatTool(appID: id, tool: "third-party")
        guard case .blocked(let reason) = setup.inspect([id])[id] else { Issue.record("Expected a blocked third-party mapping."); return }
        #expect(reason.contains("different Steam compatibility tool"))
    }
}

@Suite struct SteamPlayUpdateOfferTests {
    @Test func anInstallMadeByAnEarlierTanninIsOfferedOneUpdate() throws {
        let home = Home()
        defer { home.remove() }
        let paths = home.paths
        try home.unpack("4.8.3")
        try home.build(.wine1119)
        try home.stageEarlierKit()

        let kit = NotProtonKit(paths: paths)
        #expect(kit.stagedVersion == Pins.notProtonEarlierVersion)
        #expect(kit.isBehind)
        #expect(kit.payload.path.contains("notproton-\(Pins.notProtonEarlierVersion)"))

        let upkeep = Upkeep(paths: paths, gameIsRunning: { false })
        #expect(upkeep.plan() == [.steamPlay])
        #expect(upkeep.steamPlayDownloadBytes() == (Pins.notProton.size ?? 0) + (Pins.engine1119.size ?? 0))

        // A zero-byte file still needs a download. Only a complete cached file can be excluded.
        try FileManager.default.createDirectory(at: paths.downloads, withIntermediateDirectories: true)
        let cache = paths.downloads.appending(path: Pins.notProton.name)
        try Data().write(to: cache)
        #expect(upkeep.steamPlayDownloadBytes() == (Pins.notProton.size ?? 0) + (Pins.engine1119.size ?? 0))
        let file = try FileHandle(forWritingTo: cache)
        try file.truncate(atOffset: UInt64(try #require(Pins.notProton.size)))
        try file.close()
        #expect(upkeep.steamPlayDownloadBytes() == Pins.engine1119.size)

        // The record says what is really there, not what this Tannin would install.
        let record = try #require(InstallRecord.current(paths: paths))
        #expect(record.shared.bridgeVersion == Pins.notProtonEarlierVersion)
        #expect(record.runners.first?.engineVersion == "4.8.3")

        #expect(throws: UpkeepError.self) { try Upkeep(paths: paths, gameIsRunning: { true }).run(.steamPlay) }
        #expect(upkeep.plan() == [.steamPlay])
    }

    @Test func eachPartBehindIsEnoughForTheOffer() throws {
        // Only the engine is an earlier release.
        let engine = Home()
        defer { engine.remove() }
        try engine.unpack("4.8.3")
        try engine.build(.wine1119)
        try engine.noteStagedKit(Pins.notProtonVersion)
        #expect(Upkeep(paths: engine.paths, gameIsRunning: { false }).steamPlayIsBehind)

        // Only the bridge is.
        let bridge = Home()
        defer { bridge.remove() }
        try bridge.unpack(EngineSpec.wine1119.version)
        try bridge.build(.wine1119)
        try bridge.stageEarlierKit()
        #expect(Upkeep(paths: bridge.paths, gameIsRunning: { false }).steamPlayIsBehind)
        #expect(Upkeep(paths: bridge.paths, gameIsRunning: { false }).steamPlayDownloadBytes() == Pins.notProton.size)

        // Only the add-on inside Steam is: Steam Play was added by an earlier Tannin, which kept no note.
        let addon = Home()
        defer { addon.remove() }
        try addon.unpack(EngineSpec.wine1119.version)
        try addon.build(.wine1119)
        try addon.noteStagedKit(Pins.notProtonVersion)
        #expect(!Upkeep(paths: addon.paths, gameIsRunning: { false }).steamPlayIsBehind)
        try addon.addSteamPlay()
        #expect(SteamAddon(paths: addon.paths).installedVersion() == Pins.notProtonEarlierVersion)
        #expect(Upkeep(paths: addon.paths, gameIsRunning: { false }).steamPlayIsBehind)
        try Pins.notProtonVersion.write(to: SteamAddon(paths: addon.paths).versionNote, atomically: true, encoding: .utf8)
        #expect(SteamAddon(paths: addon.paths).installedVersion() == Pins.notProtonVersion)
        #expect(!Upkeep(paths: addon.paths, gameIsRunning: { false }).steamPlayIsBehind)
        #expect(InstallRecord.current(paths: addon.paths)?.shared.addonVersion == Pins.notProtonVersion)
    }

    @Test func aMacSetUpByThisTanninIsOfferedNothing() throws {
        let home = Home()
        defer { home.remove() }
        try home.unpack(EngineSpec.forSetup.version)
        try home.build(.forSetup)
        try home.noteStagedKit(Pins.notProtonVersion)
        let upkeep = Upkeep(paths: home.paths, gameIsRunning: { false })
        #expect(!upkeep.steamPlayIsBehind)
        #expect(upkeep.steamPlayDownloadBytes() == 0)
        #expect(!upkeep.plan().contains(.steamPlay))
        #expect(NotProtonKit(paths: home.paths).version == Pins.notProtonVersion)
    }

    @Test func aCopyOfSteamSomewhereElseIsNotTheRealOne() {
        let home = Home()
        #expect(!SteamAddon(paths: home.paths).isTheRealSteam)
        #expect(SteamAddon(paths: Paths()).isTheRealSteam)
        #expect(SteamAddon(paths: home.paths).installedVersion() == nil)
    }

    @Test func aNewerSteamBuildIsNoticedAndAnOlderOrUnknownOneIsNot() {
        func status(_ build: String?) -> TanninStatus {
            TanninStatus(steamInstalled: true, steamPlay: .on, steamBuild: build, steamRunning: false, steamIsValveSigned: false,
                         addonLoaded: true, updateFreeze: false, engineInstalled: true, engineWine: "11.23", d3dMetalVersion: nil,
                         bridgeVersion: Pins.notProtonVersion, runnerProblems: [])
        }
        #expect(!status(Pins.steamTriedBuild).steamIsNewerThanTested)
        #expect(status("1796257707").steamIsNewerThanTested)
        #expect(!status("1788652215").steamIsNewerThanTested)
        #expect(!status(nil).steamIsNewerThanTested)
        #expect(!status("unknown").steamIsNewerThanTested)
    }
}
