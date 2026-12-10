import Foundation
import Testing

@testable import TanninCore

@Suite struct ProfileUpdateTests {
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

    try change(game, field: "revision", to: profile.game.revision + 1)
    #expect(try state() == .update)
    #expect(try state(bundled: false) == .ready)
    try stage(game)
    try change(launcher, field: "title", to: "Earlier launcher")
    #expect(try state() == .update)
    try stage(launcher)
    try change(manifest, field: "sha256", to: String(repeating: "0", count: 64))
    #expect(try state() == .update)
    try stage(manifest)
    try ProfileAuthoring.write(Data(), to: staged.appending(path: "games/77.json"))
    try ProfileAuthoring.write(Data(), to: staged.appending(path: "components/unused/component.json"))
    #expect(try state() == .ready)

    try ProfileAuthoring.write(Data(), to: descriptor)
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
    for stamp in ["\(digest)\nold-game-fingerprint\n", "\(ProfileSteamTool.stockDigest)\n\(digest)\nold-game-fingerprint\n"] {
      try ProfileAuthoring.write(Data(stamp.utf8), to: marker)
      #expect(tool.installedDriverIsUsable)
    }
    try ProfileAuthoring.write(Data("damaged".utf8), to: helper)
    #expect(!tool.installedDriverIsUsable)
  }
}
