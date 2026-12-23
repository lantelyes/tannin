import Foundation
import Testing
@testable import TanninCore

@Suite struct KosmicKrispTests {
    private let fm = FileManager.default

    private func write(_ text: String, to file: URL) throws {
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    /// A Mac that has one Wine with its runner, as far as `EngineStore.isInstalled` looks.
    private func makeMac(_ spec: EngineSpec = .wine1123) throws -> Paths {
        let home = fm.temporaryDirectory.appending(path: "tannin-kosmic-\(UUID().uuidString)")
        let paths = Paths(home: home, steamApp: home.appending(path: "Applications/Steam.app"))
        let engine = Engine(paths: paths, spec: spec)
        for file in Engine.requiredFiles { try write("", to: engine.wine.appending(path: file)) }
        let runner = Runner(paths: paths, spec: spec).root
        try fm.createDirectory(at: runner.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: engine.wine, to: runner)
        try #require(EngineStore(paths: paths).installed() == [spec])
        return paths
    }

    private func makeDownload(_ paths: Paths, _ text: String = "new") throws -> URL {
        let ready = paths.tannin.appending(path: "ready-\(UUID().uuidString)")
        for file in KosmicKrisp.requiredFiles { try write(text, to: ready.appending(path: file)) }
        return ready
    }

    private func kosmicKrisp(_ paths: Paths, running: Bool = false) -> KosmicKrisp {
        KosmicKrisp(paths: paths, gameIsRunning: { running }, disposal: .delete)
    }

    private func plugins(_ paths: Paths) throws -> String {
        try String(contentsOf: LayerStore(paths: paths, spec: .wine1123).pluginsFile, encoding: .utf8)
    }

    @Test func addingAndRemovingItTellsTheLaunchScript() throws {
        let paths = try makeMac()
        defer { try? fm.removeItem(at: paths.home) }
        let subject = kosmicKrisp(paths)
        #expect(!subject.isInstalled)
        #expect(!LayerStore(paths: paths, spec: .wine1123).pluginsText.contains("KOSMICKRISP"))

        try subject.adopt(makeDownload(paths))
        #expect(subject.isInstalled && subject.isCurrent)
        let root = subject.root.path
        let text = try plugins(paths)
        #expect(text.contains("[NOTPROTON_TANNIN_DXVK_1123]"))
        #expect(text.contains("\n\n[NOTPROTON_TANNIN_KOSMICKRISP_1123]\n"))
        #expect(text.contains("env = CX_LIBVULKAN=\(root)/driver/lib/libvulkan.1.dylib\n"))
        #expect(text.contains("env = CX_ACTIVE_GRAPHICS_BACKEND=wined3d\n"))
        #expect(text.contains("env = VK_DRIVER_FILES=\(root)/driver/share/vulkan/icd.d/kosmickrisp_icd.json\n"))
        #expect(text.contains("stage = \(root)/dxvk\noverrides = d3d9,d3d10core,d3d11,dxgi=n,b\n"))

        // A download with other hashes is an update.
        try write("earlier\n", to: subject.root.appending(path: "installed.txt"))
        #expect(subject.isInstalled && !subject.isCurrent)

        try subject.remove()
        #expect(!subject.isInstalled)
        #expect(try !plugins(paths).contains("KOSMICKRISP"))
        #expect(try plugins(paths).contains("[NOTPROTON_TANNIN_DXVK_1123]"))
    }

    @Test func aBadDownloadOrARunningGameLeavesWhatWasThere() throws {
        let paths = try makeMac()
        defer { try? fm.removeItem(at: paths.home) }
        let subject = kosmicKrisp(paths)
        try subject.adopt(makeDownload(paths, "old"))
        let broken = try makeDownload(paths)
        try fm.removeItem(at: broken.appending(path: "dxvk/dxgi.dll"))
        #expect(throws: KosmicKrispError.self) { try subject.adopt(broken) }
        let ready = try makeDownload(paths)
        #expect(throws: EngineStoreError.self) { try kosmicKrisp(paths, running: true).adopt(ready) }
        #expect(throws: EngineStoreError.self) { try kosmicKrisp(paths, running: true).remove() }
        #expect(try String(contentsOf: subject.root.appending(path: "dxvk/d3d11.dll"), encoding: .utf8) == "old")
        #expect(try plugins(paths).contains("KOSMICKRISP"))
    }

    @Test func itStaysWhileAGameUsesIt() throws {
        let paths = try makeMac()
        defer { try? fm.removeItem(at: paths.home) }
        let subject = kosmicKrisp(paths)
        try subject.adopt(makeDownload(paths))
        try write(#""UserLocalConfigStore" {}"#, to: paths.steamData.appending(path: "userdata/1/config/localconfig.vdf"))
        let config = SteamConfig(paths: paths)
        try config.setLaunchOptions(appID: "10", GameSettings(layer: .kosmicKrisp).launchOptions(engine: .wine1123))
        try config.setLaunchOptions(appID: "20", GameSettings(layer: .dxvk).launchOptions(engine: .wine1123))
        #expect(subject.appIDsUsingIt() == ["10"])
        #expect(throws: KosmicKrispError.self) { try subject.remove() }
        #expect(subject.isInstalled)
        try config.setLaunchOptions(appID: "10", "")
        try subject.remove()
        #expect(!subject.isInstalled)
    }

    @Test func itsLaunchOptionsReadBackAndComeOutCleanly() {
        let settings = GameSettings(layer: .kosmicKrisp, frameCap: 60)
        let written = settings.launchOptions(merging: "MY_FLAG=1 %command% -windowed", engine: .wine1123)
        #expect(written == "NOTPROTON_RUNNER_VARIANT=tannin-plain-1123 NOTPROTON_TANNIN_KOSMICKRISP_1123=1 DXVK_CONFIG=\"dxvk.maxFrameRate=60\" MY_FLAG=1 %command% -windowed")
        #expect(GameSettings(parsing: written) == settings)
        #expect(settings.launchOptions(merging: written, engine: .wine1123) == written)
        // Another Wine has its own names, and another renderer leaves nothing behind.
        #expect(settings.launchOptions(merging: written, engine: .wine1119).contains("NOTPROTON_TANNIN_KOSMICKRISP=1"))
        #expect(!settings.launchOptions(merging: written, engine: .wine1119).contains("1123"))
        #expect(GameSettings().launchOptions(merging: written, engine: .wine1123) == "MY_FLAG=1 %command% -windowed")
    }

    @Test func theUsersOwnDXVKSettingsStay() {
        let own = #"DXVK_CONFIG="dxgi.maxFrameLatency = 1; dxvk.maxFrameRate = 90" %command%"#
        // On another renderer the cap is theirs, and so is the spelling.
        #expect(GameSettings(parsing: own).frameCap == nil)
        #expect(GameSettings(layer: .dxmt).launchOptions(merging: own, engine: .wine1123).hasSuffix(own))
        let capped = GameSettings(layer: .kosmicKrisp, frameCap: 30).launchOptions(merging: own, engine: .wine1123)
        #expect(capped.contains(#"DXVK_CONFIG="dxgi.maxFrameLatency=1;dxvk.maxFrameRate=30""#))
        let cleared = GameSettings().launchOptions(merging: capped, engine: .wine1123)
        #expect(cleared == #"DXVK_CONFIG="dxgi.maxFrameLatency=1" %command%"#)
    }

    @Test func choosingItTurnsOffAProfilesOwnGraphics() throws {
        let profile = try ProfileCatalog.bundled.load("1174180")
        let picked = try ProfileRuntime.settings(profile, environment: [EngineSpec.wine1123.kosmicKrispPlugin: "1"], arguments: [], install: nil)
        #expect(picked.skipGraphics)
    }
}
