import Foundation
import Testing

@testable import TanninCore

/// Drafts can't be promoted until someone plays them, so check here that they at least load.
@Suite struct ProfileDraftTests {
  static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appending(path: "profile-drafts")
  static let ids = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
    .filter { UInt32($0) != nil }.sorted()

  @Test func draftsWereFound() {
    #expect(Self.ids.contains("1174180") && Self.ids.count > 1)
  }

  @Test(arguments: ids) func draftIsReadyToTry(_ id: String) throws {
    let draft = ProfileCatalog(root: Self.folder.appending(path: id))
    let recipe = try draft.load(id)
    #expect(try draft.appIDs() == [id])
    #expect(!recipe.fixes.isEmpty && !recipe.game.sources.isEmpty)
    // Promotion refuses a launcher that differs from the bundled one of the same revision.
    let bundled = ProfileCatalog.bundled.root
    for launcher in recipe.launchers {
      let file = bundled.appending(path: "launchers/\(launcher.id)/\(launcher.revision).json")
      guard FileManager.default.fileExists(atPath: file.path) else { continue }
      #expect(try JSONDecoder().decode(GameProfile.self, from: Data(contentsOf: file)) == launcher)
    }
  }
}
