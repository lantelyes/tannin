import Foundation
import Testing
@testable import TanninCore

struct RendererInventoryTests {
    private func game(_ id: String, _ layer: GraphicsLayer = .automatic, is32Bit: Bool? = false,
                      install: LibraryGame.Install = .installed) -> LibraryGame {
        LibraryGame(appID: id, name: "Game \(id)", install: install,
                    launchOptions: GameSettings(layer: layer).launchOptions(engine: .wine1123),
                    is32Bit: is32Bit)
    }

    @Test func savedProfileRequestSkipsBothDirect3DRoutesEvenWithADraft() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Stub.app"))
        let id = "1174180"
        func inventory(_ game: LibraryGame, _ version: String?, _ readiness: ProfileReadiness = .ready) -> RendererInventory {
            RendererInventory(games: [game], engines: [.wine1123], version: version,
                              profiles: [id: readiness], usage: [id: .d3dMetal]) {
                ProfileRuntime.requestsVulkan($0.appID, options: $0.launchOptions, install: home, paths: paths)
            }
        }

        let automatic = game(id)
        var draft = GameEdits(saved: automatic.settings, window: nil)
        draft.settings.layer = .d3dMetal
        #expect(draft.changed)
        #expect(inventory(automatic, "4").counts.isEmpty)
        #expect(inventory(automatic, "4").removal?.games.isEmpty == true)
        #expect(inventory(automatic, nil).counts.isEmpty)

        let saved = game(id, draft.settings.layer)
        #expect(inventory(saved, "4").counts == [.d3dMetal: 1])
        #expect(inventory(saved, nil).counts == [.dxmt: 1])
        let command = LibraryGame(appID: id, name: automatic.name, install: .installed, launchOptions: "-dx12", is32Bit: false)
        #expect(inventory(command, "4").removal?.games.map(\.id) == [id])
        try GameProfileStore(paths: paths).setEnabled(false, for: id)
        #expect(inventory(automatic, "4", .off).counts == [.d3dMetal: 1])
    }

    @Test func definiteCountsAgreeWithTheRemovalNames() {
        let games = [
            game("1"), game("2", .d3dMetal), game("3", .dxmt), game("4", .dxvk), game("5", is32Bit: true),
            game("6", is32Bit: nil), game("7", install: .installing), game("8", install: .notInstalled),
            game("9"), game("10", .dxvk, is32Bit: true), game("11", .d3dMetal, is32Bit: true)
        ]
        func inventory(_ version: String?) -> RendererInventory {
            RendererInventory(games: games, engines: [.wine1123], version: version,
                              profiles: [:], usage: ["9": .wineOwn], requestsVulkan: { _ in false })
        }
        let before = inventory("4")
        #expect(before.counts == [.d3dMetal: 2, .dxmt: 2, .dxvk: 1])
        #expect(before.removal?.games.map(\.name) == ["Game 1", "Game 2"])
        let after = inventory(nil)
        #expect(after.counts == [.dxmt: 4, .dxvk: 1])
        #expect(after.removal == nil)
    }

    @Test func unfinishedProfilesAreNotDefiniteAssignments() {
        let pending: [ProfileReadiness] = [
            .install(.wine1123, bytes: 1), .use(.wine1123), .apply, .update, .recover, .reopen, .blocked("Reason")
        ]
        for state in pending {
            let inventory = RendererInventory(games: [game("1")], engines: [.wine1123], version: "4",
                                              profiles: ["1": state], usage: [:], requestsVulkan: { _ in false })
            #expect(inventory.counts.isEmpty)
            #expect(inventory.removal?.games.isEmpty == true)
        }
    }

    @Test func confirmationRequiresTheSameGamesVersionAndEngines() throws {
        func review(_ id: String, version: String? = "4", engines: [EngineSpec] = [.wine1123]) -> RendererInventory.Removal? {
            RendererInventory(games: [game(id)], engines: engines, version: version,
                              profiles: [:], usage: [:], requestsVulkan: { _ in false }).removal
        }
        let approved = try #require(review("1"))
        var removals = 0
        func remove(_ current: RendererInventory.Removal?) throws {
            try approved.validate(against: current)
            removals += 1
        }
        for changed in [review("2"), review("1", version: nil), review("1", version: "3"), review("1", engines: [.wine1119])] {
            #expect(throws: EngineStoreError.self) { try remove(changed) }
        }
        #expect(removals == 0)
        try remove(review("1"))
        #expect(removals == 1)
    }

    @Test func latePickerAndDropsCannotOverwriteReviewOrInstallAfterCancellation() {
        var selection = RendererSelection()
        var checked: [String] = []
        var installed: [String] = []
        func choose(_ source: String, _ ticket: UUID, wine: Bool = true, busy: Bool = false) {
            guard selection.claim(ticket, hasWine: wine, busy: busy) else { return }
            checked.append(source)
        }
        func finishWait(_ request: UUID, wine: Bool = true) {
            guard selection.accepts(request, hasWine: wine, busy: false), let source = checked.last else { return }
            installed.append(source)
        }

        choose("No Wine", selection.ticket, wine: false)
        #expect(checked.isEmpty)
        let picker = selection.ticket
        choose("First", picker)
        choose("Duplicate", picker)
        let stale = selection.ticket
        selection.invalidate() // Begin the wait.
        let request = selection.ticket
        choose("Drop during wait", request, busy: true)
        choose("Late file importer", stale)
        #expect(checked == ["First"])
        finishWait(request, wine: false)
        selection.invalidate() // Cancel, then reopen.
        finishWait(request)
        choose("Cancelled callback", request)
        #expect(installed.isEmpty)
        #expect(checked == ["First"])
        choose("Replacement", selection.ticket)
        selection.invalidate()
        finishWait(selection.ticket)
        #expect(installed == ["Replacement"])
    }

    @Test func missingWineIsRejectedBeforeOpeningImageAndApplyingReview() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Stub.app"))
        let store = EngineStore(paths: paths, gameIsRunning: { false }, disposal: .delete)
        let image = home.appending(path: "missing.dmg")
        do {
            _ = try store.checkD3DMetal(from: image)
            Issue.record("Verification must require an installed Wine runner.")
        } catch GPTKError.runnerMissing {}
        let review = RendererReview(source: image, proposed: "4", installed: nil, engines: [.wine1123])
        do {
            try store.addD3DMetal(from: image, review: review)
            Issue.record("A removed target engine must invalidate the review.")
        } catch EngineStoreError.reviewChanged {}
        #expect(!FileManager.default.fileExists(atPath: paths.gptk.path))
    }
}
