import Foundation
import Testing
@testable import TanninCore

/// These tests model Steam acknowledgements and failure modes without opening the client or any game.
struct GameSessionTests {
    private func action(install: LibraryGame.Install = .installed, running: Bool = false, starting: Bool = false,
                        blocked: Bool = false, setup: Bool = false, edited: Bool = false,
                        failed: Bool = false, handoff: Bool = false) -> GameAction {
        .resolve(install: install, running: running, starting: starting, checked: true, blocked: blocked,
                 setup: setup, edited: edited, failed: failed, handoffFailed: handoff)
    }

    @Test func onlyCleanReadyOrRetryCanLaunchWithoutSaving() {
        #expect(action().canLaunch)
        #expect(action(failed: true) == .retry)
        #expect(action(edited: true, failed: true) == .saveAndPlay)
        #expect(!action(edited: true).canLaunch)
        #expect(action(setup: true, edited: true) == .setup)
        #expect(action(blocked: true, setup: true) == .blocked)
        #expect(action(handoff: true) == .openSteam)
        #expect(action(install: .notInstalled) == .install)
        #expect(action(install: .installing, setup: true) == .installing)
        #expect(action(starting: true, failed: true) == .starting)
        #expect(action(running: true, starting: true, failed: true) == .running)
    }

    @Test func staleResponsesAndDuplicateClicksCannotStartAnotherRequest() throws {
        var requests = LaunchRequests()
        let firstToken = requests.begin("1174180")
        let first = try #require(firstToken)
        #expect(requests.begin("1174180") == nil)
        let finished = requests.finish("1174180", token: first)
        #expect(finished)
        let retryToken = requests.begin("1174180")
        let retry = try #require(retryToken)
        let stale = requests.finish("1174180", token: first)
        #expect(!stale)
        #expect(requests.contains("1174180"))
        let retried = requests.finish("1174180", token: retry)
        #expect(retried)
        #expect(requests.isEmpty)
    }

    @Test func draftsPreserveValuesWhenTryingAnotherRenderer() {
        var edits = GameEdits(saved: GameSettings(layer: .dxmt, upscaling: 1.5), window: nil)
        edits.settings.layer = .dxvk
        edits.settings.backgroundEffects = true
        #expect(edits.settings.keeping(onlyWhatAppliesTo: .dxvk).upscaling == nil)
        edits.settings.layer = .dxmt
        #expect(edits.settings.keeping(onlyWhatAppliesTo: .dxmt).upscaling == 1.5)
        #expect(edits.settings.keeping(onlyWhatAppliesTo: .dxmt).backgroundEffects == nil)
        #expect(edits.settings.backgroundEffects == true)
    }

    @Test func externalChangesRequireAChoiceOnlyWhenEdited() {
        var edits = GameEdits(saved: .init(), window: nil)
        edits.window = .usual
        let change = GameSettings(layer: .dxvk)
        #expect(!edits.conflicts(with: change, window: nil))
        #expect(edits.rebased(on: change, window: nil).settings == change)
        edits.settings.frameCap = 30
        #expect(edits.conflicts(with: change, window: nil))
        #expect(edits.rebased(on: change, window: nil).settings.frameCap == 30)
    }

    @Test func failedWindowWriteRestoresLaunchOptions() {
        var stored = "old"
        var size: FixedWindow.Size?
        #expect(throws: GameSaveError.verification) {
            try GameEdits.write(old: "old", new: "new", oldSize: nil, newSize: .usual,
                                readOptions: { stored }, writeOptions: { stored = $0 }, readSize: { size },
                                writeSize: { desired in
                                    size = desired
                                    if desired != nil { throw GameSaveError.verification }
                                })
        }
        #expect(stored == "old")
        #expect(size == nil)
    }

    @Test func windowOnlySaveNeverTouchesSteamOptions() throws {
        var size: FixedWindow.Size?
        try GameEdits.write(old: "keep", new: "keep", oldSize: nil, newSize: .usual,
                            readOptions: { "keep" }, writeOptions: { _ in Issue.record("Unexpected Steam edit") },
                            readSize: { size }, writeSize: { size = $0 })
        #expect(size == .usual)
    }

    @Test func rollbackDoesNotOverwriteAnExternalChange() {
        var stored = "old"
        #expect(throws: GameSaveError.restore) {
            try GameEdits.write(old: "old", new: "new", oldSize: nil, newSize: .usual, readOptions: { stored },
                                writeOptions: { stored = $0 }, readSize: { nil }, writeSize: { _ in
                                    stored = "external"
                                    throw GameSaveError.conflict
                                })
        }
        #expect(stored == "external")
    }

    @Test func uninstalledGameSearchAndNavigation() throws {
        let game = LibraryGame(appID: "15210", name: "Silent Hunter III", install: .notInstalled, sizeOnDisk: nil,
                               launchOptions: "", is32Bit: nil, art: .none)
        let library = Library(installed: [], notInstalled: [game])
        #expect(library.matching("  silent  \n").notInstalled == [game])
        #expect(library.matching("    ") == library)
        #expect(library.matching("different").all.isEmpty)
        #expect(try SteamLauncher.address(for: .library) == "steam://open/library")
        #expect(try SteamLauncher.address(for: .downloads) == "steam://open/downloads")
    }

    @Test func nativeAndWineActivitiesAndFailedProbes() {
        let paths = Paths(home: URL(fileURLWithPath: "/example"))
        #expect(GameActivity.inspect(commands: "/Steam/steamapps/common/Example/Game", paths: paths) == .active)
        #expect(GameActivity.inspect(commands: paths.notproton.path + "/launchers/123/Wine", paths: paths) == .active)
        #expect(GameActivity.inspect(commands: "/Applications/Steam.app/Contents/MacOS/steam_osx", paths: paths) == .idle)
        #expect(GameActivity.inspect(commands: "", paths: paths) == .unknown)
        #expect(throws: GameSaveError.cannotVerifyIdle) { try GameActivity.unknown.requireIdle() }
    }
}
