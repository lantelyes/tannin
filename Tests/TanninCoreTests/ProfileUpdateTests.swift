import Foundation
import Testing

@testable import TanninCore

@Suite struct ProfileUpdateTests {
  @Test func legacyRDR2LaunchOptionsSelectTheCurrentDriverOnlyOnAutomatic() throws {
    let profile = try ProfileCatalog.bundled.load("1174180")
    let key = "NOTPROTON_RUNNER_VARIANT"
    let legacy = "rdr2-vulkan-linear-1123"
    let current = "tannin-rdr2-vulkan-1123"
    for env in [[:], [key: ""], [key: legacy], [key: current]] {
      let launch = try ProfileRuntime.settings(profile, environment: env, arguments: [], install: nil)
      #expect(!launch.skipGraphics)
      #expect((launch.values[key] ?? env[key]) == current)
    }
    for (env, args) in [
      ([key: "my-runner"], []),
      ([key: legacy, "NOTPROTON_ENV_TANNIN_LAYER": "dxmt"], []),
      ([key: legacy, EngineSpec.wine1123.dxvkPlugin: "1"], []),
      ([key: legacy], ["-dx12"]),
    ] {
      let launch = try ProfileRuntime.settings(profile, environment: env, arguments: args, install: nil)
      #expect(launch.skipGraphics)
      #expect(launch.values[key] == nil)
    }
  }

  @Test func runnerMustContainTheBundledDriverEvenWhenTheVariantNameMatches() throws {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let store = GameProfileStore(paths: Paths(home: home))
    let tool = ProfileSteamTool(store: store, spec: .wine1123)
    let name = "tannin-rdr2-vulkan-1123"
    let root = home.appending(path: "crossover-tannin-1123+\(name)@old/CrossOver")
    let library = root.appending(path: "lib/libMoltenVK.dylib")
    #expect(tool.runnerMatchesComponent("wine-supplied", root: root))
    #expect(!tool.runnerMatchesComponent(name, root: root))
    try ProfileAuthoring.write(Data("older driver".utf8), to: library)
    #expect(!tool.runnerMatchesComponent(name, root: root))
    let source = store.catalog.root.appending(path: "components/\(name)/libMoltenVK.dylib")
    try ProfileAuthoring.write(Data(contentsOf: source), to: library)
    #expect(tool.runnerMatchesComponent(name, root: root))
  }

  @Test func onlyGameLauncherAndReferencedDriverChangesOfferAnUpdate() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: home) }
    let store = GameProfileStore(paths: Paths(home: home))
    let profile = try store.catalog.load("1174180")
    let tool = ProfileSteamTool(store: store, spec: .wine1123)
    let staged = tool.directory.appending(path: "Profiles")
    func state(bundled: Bool = true) throws -> ProfileReadiness {
      try tool.installedProfileState(profile, usesBundledRecipe: bundled)
    }
    func stage(_ path: String) throws {
      try ProfileAuthoring.write(Data(contentsOf: store.catalog.root.appending(path: path)), to: staged.appending(path: path))
    }
    func change(_ path: String, field: String, to value: Any) throws {
      let url = staged.appending(path: path)
      var object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
      object[field] = value
      try ProfileAuthoring.write(JSONSerialization.data(withJSONObject: object), to: url)
    }
    let game = "games/1174180.json"
    let launcher = "launchers/rockstar/1.json"
    let name = try #require(profile.fixes.compactMap { fix -> String? in
      if case .variant(let name, _) = fix.operation { return name }
      return nil
    }.first)
    let manifest = "components/\(name)/component.json"
    let library = store.catalog.root.appending(path: "components/\(name)/libMoltenVK.dylib")
    let digest = try Hashing.sha256(of: library)
    let tree = store.root.appending(path: "components/\(digest)")
    let asset = tree.appending(path: "libMoltenVK.dylib")
    let descriptor = store.paths.notproton.appending(path: "variants/\(name).conf")
    let text = "[\(name)]\nlabel = \(name)\nsrc = \(tree.path)\ndst = lib\nbuild = \(profile.game.engine)\n"
    #expect(try state() == .apply)
    try stage(game)
    try stage(launcher)
    try stage(manifest)
    try ProfileAuthoring.write(Data(contentsOf: library), to: asset)
    try ProfileAuthoring.write(Data(text.utf8), to: descriptor)
    #expect(try state() == .ready)

    for previous in [1, 2] {
      try change(game, field: "revision", to: previous)
      #expect(try state() == .update)
    }
    #expect(try state(bundled: false) == .ready)
    try stage(game)
    try change(launcher, field: "title", to: "Earlier launcher")
    #expect(try state() == .update)
    try stage(launcher)
    let previousDigest = "294e9ef77c6036ab4f4d93117d752b6e31fa6c8c4345bc085e062a6ee3ced80a"
    try change(manifest, field: "sha256", to: previousDigest)
    #expect(try state() == .update)
    try stage(manifest)
    try ProfileAuthoring.write(Data(), to: staged.appending(path: "games/77.json"))
    try ProfileAuthoring.write(Data(), to: staged.appending(path: "components/unused/component.json"))
    #expect(try state() == .ready)

    let stale = text.replacingOccurrences(of: digest, with: previousDigest)
    try ProfileAuthoring.write(Data(stale.utf8), to: descriptor)
    #expect(try state() == .apply)
    try ProfileAuthoring.write(Data(text.utf8), to: descriptor)
    try ProfileAuthoring.write(Data(), to: asset)
    #expect(try state() == .apply)
  }

  @Test func previewMigrationKeepsArgumentsAndExistingRendererChoices() {
    let raw = #"CUSTOM="two words" DXVK_CONFIG="custom.name=a b" %command% -foo "bar baz""#
    let original = GameSettings(layer: .dxmt, frameCap: 30).launchOptions(merging: raw, engine: .wine1123)
    let explicit = GameSettings(layer: .dxvk, frameCap: 30).launchOptions(merging: raw, engine: .wine1123)
    let preview = explicit.replacingOccurrences(of: #"DXVK_CONFIG="custom.name=a b""#, with: #"DXVK_CONFIG="custom.name=a b"";dxvk.maxFrameRate=30""#)
    #expect(GameSettings.restoringPreviewOptions("TANNIN_DXVK_FALLBACK=dxmt " + preview, engine: .wine1123) == original)
    #expect(GameSettings.restoringPreviewOptions(preview, engine: .wine1123) == explicit)
    #expect(GameSettings.restoringPreviewOptions(original, engine: .wine1123) == original)
    #expect(GameSettings.restoringPreviewOptions(raw, engine: .wine1119) == raw)
  }

  @Test func anIntactOlderHelperCanRunTheCurrentGameRecipe() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: home) }
    let tool = ProfileSteamTool(store: GameProfileStore(paths: Paths(home: home)))
    for name in ["run", "profile-driver", "tannin", "toolmanifest.vdf", "compatibilitytool.vdf", "build", "flavor"] {
      let file = tool.directory.appending(path: name)
      try ProfileAuthoring.write(Data(name.utf8), to: file)
      try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }
    let helper = tool.directory.appending(path: "tannin")
    let digest = try Hashing.sha256(of: helper)
    let marker = tool.directory.appending(path: "tannin-profile-version")
    for stamp in ["\(digest)\nold-game-fingerprint\n", "\(ProfileSteamTool.stockDigest)\n\(digest)\nold-game-fingerprint\n",
                  "\(ProfileSteamTool.earlierStockDigests[0])\n\(digest)\nold-game-fingerprint\n"] {
      try ProfileAuthoring.write(Data(stamp.utf8), to: marker)
      #expect(tool.installedDriverIsUsable)
    }
    try ProfileAuthoring.write(Data("damaged".utf8), to: helper)
    #expect(!tool.installedDriverIsUsable)
  }
}
