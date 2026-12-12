import Foundation
import Testing
@testable import TanninCore

struct ProfileSettingsTests {
    private let id = "1174180"
    private let fm = FileManager.default

    @Test func resetPreservesTheEnabledProfileAndRequiredWine() {
        let custom = GameSettings(layer: .dxmt, frameCap: 60, performanceHUD: true, metal4: false, upscaling: 1.5)
        var edits = GameEdits(saved: custom, window: .usual, profile: true, wine: .wine1123)
        #expect(edits.personalSettings == [.renderer, .overlay, .frameCap, .metal4, .scale, .window])
        edits.reset(.frameCap)
        #expect(edits.settings.frameCap == nil)
        #expect(edits.settings.layer == .dxmt)
        #expect(edits.window == .usual)
        edits.resetPersonalSettings()
        #expect(edits.changed)
        #expect(edits.personalSettings.isEmpty)
        #expect(edits.profile == true)
        #expect(edits.wine == .wine1123)
        #expect(edits.settings == GameSettings())
        #expect(edits.settings.metal4On)
        #expect(edits.window == nil)
    }

    @Test func personalWineIsEditableOnlyWithoutAnActiveProfile() {
        var edits = GameEdits(saved: .init(), window: nil, profile: true, wine: .wine1123)
        edits.setProfile(false)
        #expect(edits.profileChanged && !edits.editsSteam)
        #expect(edits.personalSettings == [.wine])
        edits.reset(.wine)
        #expect(edits.wineChanged)
        let merged = edits.rebased(on: GameSettings(layer: .dxvk), window: .usual)
        #expect(merged.profile == false)
        #expect(merged.wine == nil)
        #expect(merged.settings.layer == .dxvk)
        #expect(merged.window == .usual)
        edits.setProfile(true)
        #expect(!edits.changed)

        var plain = GameEdits(saved: .init(metal4: true, backgroundEffects: false), window: nil)
        plain.setProfile(true)
        #expect(plain.profile == nil)
        #expect(plain.personalSettings.isEmpty)
    }

    @Test func savingProfileAndSettingsIsScopedAndDetectsChanges() throws {
        let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Stub.app"))
        let store = GameProfileStore(paths: paths)
        let config = SteamConfig(paths: paths)
        let file = paths.steamData.appending(path: "userdata/1/config/localconfig.vdf")
        try ProfileAuthoring.write(Data(#""UserLocalConfigStore" {}"#.utf8), to: file)
        try config.setLaunchOptions(appID: id, "-skipintro")
        try config.setLaunchOptions(appID: "20", "UNCHANGED=1 %command%")
        let account = try #require(config.settingsFile)
        var edits = GameEdits(saved: .init(), window: nil, profile: true)
        edits.setProfile(false)
        edits.settings.frameCap = 30
        #expect(store.isEnabled(id))
        try edits.apply(appID: id, account: account, paths: paths, restartApproved: false)
        #expect(!store.isEnabled(id))
        let saved = try #require(config.launchOptions(appID: id))
        #expect(saved.contains("-skipintro"))
        #expect(GameSettings(parsing: saved).frameCap == 30)
        #expect(config.launchOptions(appID: "20") == "UNCHANGED=1 %command%")
        #expect(throws: GameSaveError.conflict) {
            try edits.apply(appID: id, account: account, paths: paths, restartApproved: false)
        }
        var enabled = GameEdits(saved: .init(parsing: saved), window: nil, profile: false)
        enabled.setProfile(true)
        try enabled.apply(appID: id, account: account, paths: paths, restartApproved: false)
        #expect(store.isEnabled(id))
        #expect(config.launchOptions(appID: id) == saved)
    }

    @Test func publicNotesShowOnlyRevisionsNewerThanTheInstalledOne() throws {
        let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let store = GameProfileStore(paths: Paths(home: home, steamApp: home.appending(path: "Stub.app")))
        let update = try ProfileHistory.read(id: id, store: store, sample: .update)
        #expect(update.entries.map(\.revision) == [3, 1])
        #expect(update.additions.map(\.revision) == [3])
        let internalBuild = ProfileHistory(installed: 2, available: 3, requiredWine: .wine1123, entries: update.entries, isDraft: false)
        #expect(internalBuild.additions.map(\.revision) == [3])
        let current = try ProfileHistory.read(id: id, store: store, sample: .ready)
        #expect(current.additions.isEmpty)
        #expect(current.entries == update.entries)
    }

    @Test func validateHistorySeparatelyFromTheRecipe() throws {
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let catalog = ProfileCatalog(root: root)
        let notes = root.appending(path: "history/\(id).json")
        let latest = ProfileHistory.Entry(revision: 3, date: "2026-12-10", changes: ["First change"])
        let old = ProfileHistory.Entry(revision: 1, date: "2026-12-09", changes: ["Earlier change"])
        let bad = ProfileHistory.Entry(revision: 2, date: "2026-12-09", changes: ["   "])
        let future = ProfileHistory.Entry(revision: 2, date: "2026-12-12", changes: ["Later date"])
        let nonexistent = ProfileHistory.Entry(revision: 2, date: "2026-02-30", changes: ["Bad date"])
        for invalid in [[old], [latest, latest], [latest, bad], [latest, future], [latest, nonexistent], [old, latest]] {
            try ProfileAuthoring.write(JSONEncoder().encode(invalid), to: notes)
            #expect(throws: ProfileError.self) { try catalog.history(for: id, through: 3) }
        }
        try ProfileAuthoring.write(JSONEncoder().encode([latest, old]), to: notes)
        #expect(try catalog.history(for: id, through: 3) == [latest, old])
    }
}
