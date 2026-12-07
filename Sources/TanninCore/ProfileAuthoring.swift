import Foundation

public enum ProfileAuthoring {
  /// Import one publisher's declarative data; executable installer steps require a developer decision.
  public static func importHighball(
    _ url: URL, appID: String, destination: URL,
    fetch: (URL) throws -> Data = download
  ) throws {
    try GameProfile.validateAppID(appID)
    let path = url.pathComponents.filter { $0 != "/" }
    guard url.scheme == "https", url.host == "github.com", path.count == 7,
      Array(path.prefix(3)) == ["gauthierpiarrette", "highball-db", "blob"],
      Array(path[4...5]) == ["recipes", "games"], path[6].hasSuffix(".json")
    else {
      throw ProfileError(
        "Expected a github.com/gauthierpiarrette/highball-db/blob/<revision>/recipes/games/<game>.json URL."
      )
    }
    let requested = path[3]
    try GameProfile.validateID(String(path[6].dropLast(5)))
    let revision: String
    if requested.count == 40 && requested.allSatisfy(\.isHexDigit) {
      revision = requested
    } else {
      try GameProfile.validateID(requested)
      struct Commit: Decodable { let sha: String }
      revision = try JSONDecoder().decode(
        Commit.self,
        from: fetch(
          URL(
            string:
              "https://api.github.com/repos/gauthierpiarrette/highball-db/commits/\(requested)")!)
      ).sha
    }
    guard revision.count == 40, revision.allSatisfy(\.isHexDigit) else {
      throw ProfileError("Invalid upstream commit.")
    }
    let fm = FileManager.default
    guard !fm.fileExists(atPath: destination.path) else {
      throw ProfileError("The draft directory already exists.")
    }
    try fm.createDirectory(
      at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    let scratch = destination.deletingLastPathComponent().appending(path: ".import-\(UUID())")
    try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: scratch) }

    func translate(_ relative: String, id: String, isGame: Bool) throws -> GameProfile {
      let source = URL(
        string:
          "https://raw.githubusercontent.com/gauthierpiarrette/highball-db/\(revision)/recipes/\(relative).json"
      )!
      let data = try fetch(source)
      guard data.count < 2_000_000,
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
        obj["kind"] as? String == (isGame ? "game" : "launcher"),
        let title = obj["title"] as? String,
        let steps = obj["steps"] as? [[String: Any]]
      else { throw ProfileError("Invalid Highball recipe at \(source).") }
      try write(data, to: scratch.appending(path: "baseline/\(relative).json"))
      var result = GameProfile(
        schema: 1, id: id, title: title, revision: 1, engine: EngineSpec.forSetup.build,
        sources: [.init(url: source.absoluteString, revision: revision)], requires: [],
        unresolved: [], fixes: [])
      for field in ["engine", "renderer"] {
        if let value = obj[field] as? String {
          result.unresolved.append(
            "Review upstream \(field) \(value) for the selected Tannin engine.")
        }
      }
      for (index, step) in steps.enumerated() {
        let type = step["type"] as? String ?? "unknown"
        func add(_ suffix: String, _ operation: ProfileOperation) {
          let fix = ProfileFix(
            id: "\(id)-\(index)-\(suffix)", automaticRendererOnly: false, operation: operation)
          var check = result
          check.fixes = [fix]
          do {
            try check.validate()
            result.fixes.append(fix)
          } catch {
            result.unresolved.append(
              "Review unsupported \(type) step \(index) in the saved baseline.")
          }
        }
        switch type {
        case "note": break
        case "registry":
          if let key = step["key"] as? String, let name = step["name"] as? String,
            let value = step["data"] as? String,
            let kind = step["valueType"] as? String
          {
            add("registry", .registry(key: key, name: name, type: kind, value: value))
          } else {
            result.unresolved.append("Review registry step \(index).")
          }
        case "sync" where step["sync"] as? String == "none":
          add("msync", .environment(name: "WINEMSYNC", value: "0"))
          add("esync", .environment(name: "NOTPROTON_ENV_WINEESYNC", value: "0"))
        default:
          result.unresolved.append("Review \(type) step \(index) against the saved baseline.")
        }
      }
      for dependency in obj["requires"] as? [String] ?? [] {
        try GameProfile.validateID(dependency)
        if dependency == "steam" {
          result.unresolved.append("Confirm the game uses native Mac Steam in this build.")
        } else if isGame {
          let launcher = try translate("launchers/\(dependency)", id: dependency, isGame: false)
          try write(launcher, to: scratch.appending(path: "launchers/\(dependency)/1.json"))
          result.requires.append(.init(id: dependency, revision: 1))
        } else {
          result.unresolved.append("Review nested dependency \(dependency).")
        }
      }
      return result
    }
    try write(
      translate("games/" + String(path[6].dropLast(5)), id: appID, isGame: true),
      to: scratch.appending(path: "games/\(appID).json"))
    try fm.moveItem(at: scratch, to: destination)
  }

  public static func download(_ url: URL) throws -> Data {
    let result = try Shell.check(
      "/usr/bin/curl",
      [
        "--fail", "--silent", "--show-error", "--max-time", "45", "--max-filesize", "2000000",
        url.absoluteString,
      ])
    return Data(result.stdout.utf8)
  }

  public static func write<T: Encodable>(_ object: T, to file: URL) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try write(try encoder.encode(object) + Data([10]), to: file)
  }
  static func write(_ data: Data, to file: URL) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file, options: .atomic)
  }

  /// A maintainer attests to the observed gameplay; the runner supplies the recipe and launch identities.
  public static func attest(_ id: String, store: GameProfileStore, stage: String) throws {
    guard ["fresh", "relaunch"].contains(stage) else {
      throw ProfileError("Choose fresh or relaunch.")
    }
    let catalog = try store.effectiveCatalog(id)
    guard catalog.root.standardizedFileURL != store.catalog.root.standardizedFileURL else {
      throw ProfileError("Activate a draft first.")
    }
    let recipe = try catalog.load(id)
    let receipt = try JSONDecoder().decode(
      ProfileReceipt.self, from: Data(contentsOf: store.root.appending(path: "launches/\(id).json"))
    )
    guard receipt.appID == id, receipt.fingerprint == recipe.fingerprint, receipt.complete,
      receipt.draft,
      !receipt.applied.isEmpty, receipt.skipped.isEmpty
    else { throw ProfileError("This draft has no matching complete game launch.") }
    let first = catalog.root.appending(path: "verification/\(id)/fresh.json")
    if stage == "relaunch" {
      let prior = try JSONDecoder().decode(ProfileReceipt.self, from: Data(contentsOf: first))
      guard prior.fingerprint == recipe.fingerprint, prior.launch != receipt.launch,
        prior.date < receipt.date
      else {
        throw ProfileError("A second distinct launch of the same draft is required.")
      }
    }
    try write(receipt, to: catalog.root.appending(path: "verification/\(id)/\(stage).json"))
  }

  public static func promote(_ id: String, draft: ProfileCatalog, into catalog: ProfileCatalog)
    throws
  {
    let recipe = try draft.load(id)
    let folder = draft.root.appending(path: "verification/\(id)")
    let proofs = try ["fresh", "relaunch"].map {
      try JSONDecoder().decode(
        ProfileReceipt.self, from: Data(contentsOf: folder.appending(path: "\($0).json")))
    }
    guard
      proofs.allSatisfy({
        $0.appID == id && $0.complete && $0.draft && $0.skipped.isEmpty && !$0.applied.isEmpty
          && $0.fingerprint == recipe.fingerprint
      }),
      proofs[0].launch != proofs[1].launch, proofs[0].date < proofs[1].date
    else {
      throw ProfileError(
        "Test this exact recipe and its launcher revisions twice before promoting.")
    }
    let fm = FileManager.default
    if let old = try? catalog.load(id), old.fingerprint != recipe.fingerprint,
      old.game.revision >= recipe.game.revision
    {
      throw ProfileError("Increase the game revision for the changed profile.")
    }
    for launcher in recipe.launchers {
      let file = catalog.root.appending(path: "launchers/\(launcher.id)/\(launcher.revision).json")
      if fm.fileExists(atPath: file.path) {
        guard try JSONDecoder().decode(GameProfile.self, from: Data(contentsOf: file)) == launcher
        else {
          throw ProfileError(
            "Launcher \(launcher.id) revision \(launcher.revision) already has different contents.")
        }
      } else {
        try write(launcher, to: file)
      }
    }
    // Retain the exact imported documents for the maintainer’s next upstream comparison.
    for entry in recipe.launchers + [recipe.game] {
      for source in entry.sources {
        guard let url = URL(string: source.url), url.host == "raw.githubusercontent.com",
          url.pathComponents.contains("recipes"), url.pathExtension == "json"
        else { continue }
        let group = entry.id == id ? "games" : "launchers"
        let filename = url.lastPathComponent
        try GameProfile.validateID(String(filename.dropLast(5)))
        let baseline = draft.root.appending(path: "baseline/\(group)/\(filename)")
        if fm.fileExists(atPath: baseline.path) {
          let destination = catalog.root.appending(
            path: "provenance/\(id)/\(recipe.game.revision)/\(group)/\(filename)")
          try write(Data(contentsOf: baseline), to: destination)
        }
      }
    }
    try write(recipe.game, to: catalog.root.appending(path: "games/\(id).json"))
  }
}

public struct ProfileReceipt: Codable, Sendable {
  public var appID: String
  public var launch: UUID
  public var date: Date
  public var fingerprint: String
  public var draft: Bool
  public var complete: Bool
  public var applied: [String]
  public var skipped: [String]
  public var engine: String?
  public var skipReasons: [String: String]?
}
