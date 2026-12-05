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

        // A download that is already here is not counted again.
        try FileManager.default.createDirectory(at: paths.downloads, withIntermediateDirectories: true)
        try Data().write(to: paths.downloads.appending(path: Pins.notProton.name))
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
