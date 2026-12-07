import Foundation
import Testing

@testable import TanninCore

@Suite struct GameProfileTests {
  private func recipe(_ id: String, _ fixes: [ProfileFix] = []) -> GameProfile {
    GameProfile(
      schema: 1, id: id, title: id, revision: 1, engine: EngineSpec.forSetup.build, sources: [],
      requires: [], unresolved: [], fixes: fixes)
  }

  private func withCatalog(_ test: (GameProfileStore, URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let catalog = ProfileCatalog(root: root.appending(path: "catalog"))
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(
      at: catalog.root.appending(path: "games"), withIntermediateDirectories: true)
    try test(GameProfileStore(paths: Paths(home: root), catalog: catalog), root)
  }

  @Test func newGamesAndOptOutSurviveUpdates() throws {
    try withCatalog { store, _ in
      #expect(!store.hasProfile("2"))
      #expect(!store.isEnabled("2"))
      try ProfileAuthoring.write(
        recipe("2"), to: store.catalog.root.appending(path: "games/2.json"))
      #expect(store.isEnabled("2"))
      try store.setEnabled(false, for: "2")
      var next = recipe("2")
      next.revision = 2
      try ProfileAuthoring.write(next, to: store.catalog.root.appending(path: "games/2.json"))
      #expect(!store.isEnabled("2"))
      try store.setEnabled(true, for: "2")
      #expect(store.isEnabled("2"))
    }
  }

  @Test func gamesPinLauncherRevisionsIndependently() throws {
    try withCatalog { store, _ in
      var launcher = recipe("launcher")
      try ProfileAuthoring.write(
        launcher, to: store.catalog.root.appending(path: "launchers/launcher/1.json"))
      launcher.revision = 2
      try ProfileAuthoring.write(
        launcher, to: store.catalog.root.appending(path: "launchers/launcher/2.json"))
      for revision in 1...2 {
        let id = String(revision)
        var game = recipe(id)
        game.requires = [.init(id: "launcher", revision: revision)]
        try ProfileAuthoring.write(game, to: store.catalog.root.appending(path: "games/\(id).json"))
        #expect(try store.catalog.load(id).launchers.first?.revision == revision)
      }
      #expect(try store.catalog.appIDs() == ["1", "2"])
    }
  }

  @Test func explicitRendererKeepsIndependentSettings() throws {
    let fixes: [ProfileFix] = [
      .init(id: "variant", automaticRendererOnly: true, operation: .variant(name: "test-variant")),
      .init(
        id: "sync", automaticRendererOnly: false,
        operation: .environment(name: "WINEMSYNC", value: "0")),
    ]
    let profile = ResolvedGameProfile(game: recipe("1", fixes), launchers: [], fingerprint: "test")
    let shared = ProfileFix(
      id: "shared", automaticRendererOnly: false,
      operation: .library(
        asset: "plain/x86_64-windows/dxgi.dll", destination: "windows/system32/dxgi.dll"))
    let local = ProfileFix(
      id: "local", automaticRendererOnly: false,
      operation: .library(asset: "dxvk/d3d11.dll", destination: "Program Files/Launcher/d3d11.dll"))
    #expect(shared.requiresAutomaticRenderer && !local.requiresAutomaticRenderer)
    let auto = try ProfileRuntime.settings(profile, environment: [:], arguments: [], install: nil)
    #expect(auto.values["NOTPROTON_RUNNER_VARIANT"] == "test-variant")
    for env in [
      ["NOTPROTON_ENV_TANNIN_LAYER": "d3dmetal"], ["NOTPROTON_RUNNER_VARIANT": "user-choice"],
    ] {
      let manual = try ProfileRuntime.settings(
        profile, environment: env, arguments: [], install: nil)
      #expect(manual.skipGraphics)
      #expect(manual.values == ["WINEMSYNC": "0"])
    }
    #expect(
      ProfileRuntime.appID(environment: [
        "STEAM_COMPAT_APP_ID": "0", "STEAM_COMPAT_DATA_PATH": "/compatdata/1174180",
      ]) == "1174180")
    #expect(ProfileRuntime.appID(environment: ["SteamAppId": "../77"]) == nil)
  }

  @Test func editedDraftNeedsNewGameplayEvidence() throws {
    try withCatalog { store, root in
      let draft = ProfileCatalog(root: root.appending(path: "draft"))
      var game = recipe(
        "1",
        [.init(id: "flag", automaticRendererOnly: false, operation: .argument(value: "-first"))])
      try ProfileAuthoring.write(game, to: draft.root.appending(path: "games/1.json"))
      try store.setDraft(draft.root, for: "1")
      let digest = try draft.load("1").fingerprint
      let file = store.root.appending(path: "launches/1.json")
      var receipt = ProfileReceipt(
        appID: "1", launch: UUID(), date: Date(), fingerprint: digest, draft: true, complete: true,
        applied: ["flag"], skipped: [])
      try ProfileAuthoring.write(receipt, to: file)
      try ProfileAuthoring.attest("1", store: store, stage: "fresh")
      #expect(throws: ProfileError.self) {
        try ProfileAuthoring.attest("1", store: store, stage: "relaunch")
      }
      receipt.launch = UUID()
      receipt.date = receipt.date.addingTimeInterval(1)
      try ProfileAuthoring.write(receipt, to: file)
      try ProfileAuthoring.attest("1", store: store, stage: "relaunch")
      game.revision = 2
      try ProfileAuthoring.write(game, to: draft.root.appending(path: "games/1.json"))
      #expect(throws: ProfileError.self) {
        try ProfileAuthoring.promote("1", draft: draft, into: store.catalog)
      }
    }
  }
  @Test func failedGroupRollsBackAndAUserCanRemoveAnOwnedFlag() throws {
    try withCatalog { store, root in
      let game = root.appending(path: "game")
      try FileManager.default.createDirectory(at: game, withIntermediateDirectories: true)
      let command = game.appending(path: "commandline.txt")
      let manual = Data("-my-setting\r\n".utf8)
      try manual.write(to: command)
      let context = ProfileRuntime.Context(
        root: game, prefix: root, wine: "/usr/bin/false", layers: root, environment: [:])
      let first = ProfileFix(
        id: "first", automaticRendererOnly: false, operation: .argument(value: "-first"))
      let second = ProfileFix(
        id: "second", automaticRendererOnly: false, operation: .argument(value: "-second"))
      let missing = ProfileFix(
        id: "missing", automaticRendererOnly: false,
        operation: .library(asset: "absent.dll", destination: "test.dll"))
      #expect(throws: (any Error).self) {
        try ProfileRuntime.reconcile([first, missing], context: context, state: store.root)
      }
      #expect(try Data(contentsOf: command) == manual)
      _ = try ProfileRuntime.reconcile([first, second], context: context, state: store.root)
      let after = try Data(contentsOf: command)
      _ = try ProfileRuntime.reconcile([first, second], context: context, state: store.root)
      #expect(try Data(contentsOf: command) == after)
      _ = try ProfileRuntime.reconcile([], context: context, state: store.root)
      #expect(try Data(contentsOf: command) == manual)
      _ = try ProfileRuntime.reconcile([first], context: context, state: store.root)
      try manual.write(to: command)
      let result = try ProfileRuntime.reconcile([first], context: context, state: store.root)
      #expect(result.skipped == ["first"])
      #expect(try Data(contentsOf: command) == manual)
    }
  }
  @Test func wineNativeFormatStagesOnlyThePrefixCopy() throws {
    try withCatalog { _, root in
      let source = "plain/x86_64-windows/d3d11.dll"
      let destination = "windows/system32/d3d11.dll"
      let original = Data("MZ".utf8) + Data(repeating: 0, count: 62) + BuiltinMark.text + Data([1, 2, 3])
      try ProfileAuthoring.write(original, to: root.appending(path: source))
      let operation = ProfileOperation.library(asset: source, destination: destination, format: .wineNative)
      let context = ProfileRuntime.Context(root: root, prefix: root, wine: "/usr/bin/false", layers: root, environment: [:])
      let output = try context.desired(operation, current: nil)
      #expect(output == original.prefix(64) + Data(repeating: 0, count: 16) + original.suffix(3))
      #expect(try Data(contentsOf: root.appending(path: source)) == original)
      try ProfileAuthoring.write(Data("unexpected".utf8), to: root.appending(path: source))
      #expect(throws: LayerError.self) { try context.desired(operation, current: nil) }
    }
  }

  @Test func librariesWaitUntilWineFinishesItsFirstGameRefresh() throws {
    try withCatalog { store, root in
      let prefix = root.appending(path: "prefix")
      let layers = root.appending(path: "layers")
      let output = prefix.appending(path: "windows/system32/d3d11.dll")
      let source = layers.appending(path: "plain/x86_64-windows/d3d11.dll")
      try ProfileAuthoring.write(Data("plain".utf8), to: source)
      try ProfileAuthoring.write(Data("template".utf8), to: output)
      let fix = ProfileFix(
        id: "launcher-library", automaticRendererOnly: false,
        operation: .library(
          asset: "plain/x86_64-windows/d3d11.dll", destination: "windows/system32/d3d11.dll"))
      let context = ProfileRuntime.Context(
        root: prefix, prefix: prefix, wine: "/usr/bin/false", layers: layers, environment: [:])
      _ = try ProfileRuntime.reconcile(
        [fix], context: context, state: store.root, deferLibraries: true)
      #expect(try Data(contentsOf: output) == Data("template".utf8))
      try Data("refreshed by wine.inf".utf8).write(to: output)
      let run = try ProfileRuntime.reconcile([fix], context: context, state: store.root)
      #expect(run.applied == [fix.id])
      #expect(try Data(contentsOf: output) == Data("plain".utf8))
      _ = try ProfileRuntime.reconcile(
        [], context: context, state: store.root, deferLibraries: true)
      #expect(try Data(contentsOf: output) == Data("plain".utf8))
      _ = try ProfileRuntime.reconcile([], context: context, state: store.root)
      #expect(try Data(contentsOf: output) == Data("refreshed by wine.inf".utf8))
    }
  }

  @Test func importerPreservesUntranslatedDataAndPinsLauncher() throws {
    try withCatalog { _, root in
      let sha = String(repeating: "a", count: 40)
      let url = try #require(
        URL(
          string:
            "https://github.com/gauthierpiarrette/highball-db/blob/\(sha)/recipes/games/test.json"))
      let game = Data(
        #"{"kind":"game","title":"Test","requires":["launcher"],"steps":[{"type":"registry","key":"HKCU","name":"Other","data":"1","valueType":"REG_SZ"}]}"#
          .utf8)
      let launcher = Data(
        #"{"kind":"launcher","title":"Launcher","steps":[{"type":"sync","sync":"none"}]}"#.utf8)
      let draft = ProfileCatalog(root: root.appending(path: "draft"))
      try ProfileAuthoring.importHighball(url, appID: "77", destination: draft.root) { request in
        #expect(request.path.contains(sha))
        return request.lastPathComponent == "launcher.json" ? launcher : game
      }
      let result = try draft.load("77", allowUnresolved: true)
      #expect(result.game.unresolved.count == 1)
      #expect(result.launchers.first?.fixes.count == 2)
      #expect(try Data(contentsOf: draft.root.appending(path: "baseline/games/test.json")) == game)
      #expect(throws: ProfileError.self) { try draft.load("77") }
    }
  }
  @Test func freshDirectoryAtTheSameSteamPathHasIndependentOwnership() throws {
    try withCatalog { store, root in
      let fm = FileManager.default
      let game = root.appending(path: "install")
      try fm.createDirectory(at: game, withIntermediateDirectories: true)
      let context = ProfileRuntime.Context(
        root: game, prefix: root, wine: "/usr/bin/false", layers: root, environment: [:])
      let fix = ProfileFix(
        id: "flag", automaticRendererOnly: false, operation: .argument(value: "-flag"))
      _ = try ProfileRuntime.reconcile([fix], context: context, state: store.root)
      try fm.moveItem(at: game, to: root.appending(path: "first-install"))
      try fm.createDirectory(at: game, withIntermediateDirectories: true)
      let result = try ProfileRuntime.reconcile([fix], context: context, state: store.root)
      #expect(result.applied == ["flag"])
      #expect(
        try String(contentsOf: game.appending(path: "commandline.txt"), encoding: .utf8)
          == "-flag\n")
    }
  }
  @Test func updatingARecipePreservesAPlayerReplacedLibrary() throws {
    try withCatalog { store, root in
      let context = ProfileRuntime.Context(
        root: root, prefix: root, wine: "/usr/bin/false", layers: root, environment: [:])
      for asset in ["first.dll", "second.dll"] {
        try Data(asset.utf8).write(to: root.appending(path: asset))
      }
      let target = root.appending(path: "game.dll")
      let first = ProfileFix(
        id: "library", automaticRendererOnly: false,
        operation: .library(asset: "first.dll", destination: "game.dll"))
      _ = try ProfileRuntime.reconcile([first], context: context, state: store.root)
      try Data("player".utf8).write(to: target)
      let updated = ProfileFix(
        id: "library", automaticRendererOnly: false,
        operation: .library(asset: "second.dll", destination: "game.dll"))
      let result = try ProfileRuntime.reconcile([updated], context: context, state: store.root)
      #expect(result.skipped == ["library"])
      #expect(try Data(contentsOf: target) == Data("player".utf8))
    }
  }
}
