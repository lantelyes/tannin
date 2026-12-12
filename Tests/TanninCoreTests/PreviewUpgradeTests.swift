import Foundation
import Testing
@testable import TanninCore

struct PreviewUpgradeTests {
    private let fm = FileManager.default

    @Test func saveRechecksSteamAccountAndPreservesManualOptions() throws {
        let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Stub.app"))
        let file = paths.steamData.appending(path: "userdata/1/config/localconfig.vdf")
        try ProfileAuthoring.write(Data(#""UserLocalConfigStore" {}"#.utf8), to: file)
        let config = SteamConfig(paths: paths)
        try config.setLaunchOptions(appID: "10", "-skipintro")
        try config.setLaunchOptions(appID: "20", "UNCHANGED=1 %command%")
        let account = try #require(config.settingsFile)
        var first = GameEdits(saved: .init(), window: nil)
        first.settings.frameCap = 30
        try config.setLaunchOptions(appID: "10", "-skipintro -windowed")
        try first.apply(appID: "10", account: account, paths: paths, restartApproved: false)
        let updated = try #require(config.launchOptions(appID: "10"))
        #expect(updated.contains("-skipintro -windowed"))
        #expect(GameSettings(parsing: updated).frameCap == 30)
        #expect(config.launchOptions(appID: "20") == "UNCHANGED=1 %command%")
        var second = GameEdits(saved: GameSettings(parsing: updated), window: nil)
        second.settings.frameCap = 60
        let another = paths.steamData.appending(path: "userdata/2/config/localconfig.vdf")
        try ProfileAuthoring.write(Data(#""UserLocalConfigStore" {}"#.utf8), to: another)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(20)], ofItemAtPath: another.path)
        #expect(throws: GameSaveError.accountChanged) {
            try second.apply(appID: "10", account: account, paths: paths, restartApproved: false)
        }
        #expect(config.launchOptions(appID: "10") == nil)
    }

    @Test func explicitSettingsAndOptOutOverrideTheVulkanCaption() throws {
        let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Stub.app"))
        let store = GameProfileStore(paths: paths)
        func requests(_ options: String) -> Bool {
            ProfileRuntime.requestsVulkan("1174180", options: options, install: home, paths: paths)
        }
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        #expect(requests(""))
        #expect(!requests("NOTPROTON_RUNNER_VARIANT=thirdParty %command%"))
        #expect(!requests("NOTPROTON_ENV_TANNIN_LAYER=d3dmetal %command%"))
        #expect(!requests("-dx12"))
        let file = home.appending(path: "commandline.txt")
        try Data("-sgadriver=dx12".utf8).write(to: file)
        #expect(!requests(""))
        try fm.removeItem(at: file)
        try store.setEnabled(false, for: "1174180")
        #expect(!requests(""))
        #expect(ProfileSetup(store: store).inspect(["1174180"])["1174180"] == .off)
    }
}
