import Foundation
import Testing
@testable import TanninCore

struct ProfileSetupTests {
    private let id = "1174180"

    @Test func interruptedSetupStaysBoundToTheReviewedSteamAccount() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Stub.app"))
        let setup = ProfileSetup(store: GameProfileStore(paths: paths))
        let config = SteamConfig(paths: paths, steamIsRunning: { false })
        let tool = ProfileSteamTool(store: setup.store)
        let first = paths.steamData.appending(path: "userdata/1/config/localconfig.vdf")
        let second = paths.steamData.appending(path: "userdata/2/config/localconfig.vdf")
        try ProfileAuthoring.write(Data(), to: paths.steamConfig)
        try ProfileAuthoring.write(Data(), to: first)
        try config.setLaunchOptions(appID: id, "-first")
        let reviewed = try #require(config.settingsFile)
        var snapshot = ProfileSetup.Checkpoint(restart: false)
        try setup.capture(&snapshot, id: id, tool: tool, config: config)
        let file = setup.store.root.appending(path: "setup/\(id).json")
        try ProfileAuthoring.write(snapshot, to: file)
        let bytes = try Data(contentsOf: file)
        let saved = try JSONDecoder().decode(ProfileSetup.Checkpoint.self, from: bytes)
        #expect(saved.account == reviewed)
        try config.setCompatTool(appID: id, tool: tool.name)
        try config.setLaunchOptions(appID: id, "-during-setup")
        try ProfileAuthoring.write(Data(), to: second)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(30)], ofItemAtPath: second.path)
        try config.setLaunchOptions(appID: id, "-second")
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(30)], ofItemAtPath: second.path)
        let now = try #require(config.settingsFile)
        try #require(now != reviewed)
        let files = [first, second, paths.steamConfig, file]
        let before = try files.map { try Data(contentsOf: $0) }

        // Neither a pending confirmation nor a fresh request from account 2 may resume account 1's journal.
        for approval in [reviewed, now] {
            #expect(throws: GameSaveError.accountChanged) {
                try setup.run(id, context: WorkContext(), approvedAccount: approval) { _ in }
            }
        }
        #expect(throws: GameSaveError.accountChanged) {
            try setup.restore(saved, id: id, tool: tool, config: config)
        }
        let after = try files.map { try Data(contentsOf: $0) }
        #expect(after == before)
        #expect(config.launchOptions(appID: id) == "-second")

        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: first.path)
        try setup.restore(saved, id: id, tool: tool, config: config)
        #expect(try VDF.load(first).value(at: SteamConfig.launchOptionsPath(id))?.string == "-first")
        #expect(try VDF.load(second).value(at: SteamConfig.launchOptionsPath(id))?.string == "-second")
        #expect(config.compatTool(appID: id) == nil)
    }

    @Test func legacyJournalRestoresSharedRoutingWithoutCopyingUnownedLaunchOptions() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Stub.app"))
        let setup = ProfileSetup(store: GameProfileStore(paths: paths))
        let config = SteamConfig(paths: paths, steamIsRunning: { false })
        let tool = ProfileSteamTool(store: setup.store)
        let local = paths.steamData.appending(path: "userdata/2/config/localconfig.vdf")
        try ProfileAuthoring.write(Data(), to: paths.steamConfig)
        try ProfileAuthoring.write(Data(), to: local)
        try config.setLaunchOptions(appID: id, "-keep")
        try config.setCompatTool(appID: id, tool: tool.name)
        let original = try Data(contentsOf: local)
        let legacy = """
        {"restart":false,"captured":true,"options":"-unknown-owner","backedUp":true,
         "backupID":"F676CFC1-1D57-4713-B0AE-6C7189530B60","finished":false}
        """
        let checkpoint = try JSONDecoder().decode(ProfileSetup.Checkpoint.self, from: Data(legacy.utf8))
        #expect(checkpoint.account == nil)
        #expect(checkpoint.backedUp)
        try setup.restore(checkpoint, id: id, tool: tool, config: config)
        #expect(try Data(contentsOf: local) == original)
        #expect(config.compatTool(appID: id) == nil)
    }
}
