import CryptoKit
import Foundation

public struct ProfileError: Error, CustomStringConvertible {
  public let description: String
  public init(_ message: String) { description = message }
}

public struct LauncherPin: Codable, Hashable, Sendable {
  public var id: String
  public var revision: Int
}

public struct ProfileSource: Codable, Hashable, Sendable {
  public var url: String
  public var revision: String
}

public enum ProfileLibraryFormat: String, Codable, Sendable {
  /// WineD3D from the installed engine, loaded from the Windows prefix.
  case wineNative
}

public enum ProfileOperation: Codable, Equatable, Sendable {
  case environment(name: String, value: String)
  case variant(name: String, aliases: [String]? = nil)
  case argument(value: String)
  case rdr2Video(setting: RDR2VideoSetting)
  case registry(key: String, name: String, type: String, value: String)
  case library(asset: String, destination: String, format: ProfileLibraryFormat? = nil)

  var isRDR2Video: Bool {
    if case .rdr2Video = self { return true }
    return false
  }

  func hasSameTarget(as other: Self) -> Bool {
    switch (self, other) {
    case (.registry(let a, let b, _, _), .registry(let c, let d, _, _)):
      return a.caseInsensitiveCompare(c) == .orderedSame
        && b.caseInsensitiveCompare(d) == .orderedSame
    case (.library(_, let a, _), .library(_, let b, _)):
      return a.caseInsensitiveCompare(b) == .orderedSame
    default: return self == other
    }
  }

}

public struct ProfileFix: Codable, Equatable, Sendable {
  public var id: String
  public var automaticRendererOnly: Bool
  public var operation: ProfileOperation

  /// A system32 graphics DLL affects the entire prefix, including the player's chosen game renderer.
  var requiresAutomaticRenderer: Bool {
    if case .library(_, let destination, _) = operation, destination.hasPrefix("windows/system32/") {
      return true
    }
    return automaticRendererOnly
  }

}

public struct GameProfile: Codable, Equatable, Sendable {
  public var schema: Int
  public var id: String
  public var title: String
  public var revision: Int
  public var engine: String
  public var sources: [ProfileSource]
  public var requires: [LauncherPin]
  public var unresolved: [String]
  public var fixes: [ProfileFix]

  static func validateID(_ id: String) throws {
    guard !id.isEmpty, id.count <= 90,
      id.utf8.allSatisfy({
        (97...122).contains($0) || (48...57).contains($0) || $0 == 45
      })
    else { throw ProfileError("Invalid profile identifier: \(id)") }
  }

  public static func validateAppID(_ id: String) throws {
    guard let number = UInt32(id), number > 0, String(number) == id else {
      throw ProfileError("Invalid Steam app ID: \(id)")
    }
  }

  func validate() throws {
    try Self.validateID(id)
    guard schema == 1, revision > 0, !title.isEmpty,
      EngineSpec.all.contains(where: { $0.build == engine })
    else {
      throw ProfileError("Unsupported schema, revision, or engine in \(id).")
    }
    guard Set(fixes.map(\.id)).count == fixes.count, Set(requires.map(\.id)).count == requires.count
    else {
      throw ProfileError("Duplicate fix or launcher in \(id).")
    }
    for pin in requires {
      try Self.validateID(pin.id)
      guard pin.revision > 0 else { throw ProfileError("Invalid launcher revision.") }
    }
    for fix in fixes {
      try Self.validateID(fix.id)
      switch fix.operation {
      case .environment(let name, let value):
        guard ["WINEMSYNC", "NOTPROTON_ENV_WINEESYNC"].contains(name), ["0", "1"].contains(value)
        else { throw ProfileError("Unsupported environment setting in \(fix.id).") }
      case .variant(let name, let aliases):
        for identifier in [name] + (aliases ?? []) { try Self.validateID(identifier) }
      case .rdr2Video:
        guard id == "1174180", fix.automaticRendererOnly else {
          throw ProfileError("RDR2 video settings require the automatic RDR2 renderer.")
        }
      case .argument(let value):
        guard value.hasPrefix("-"), !value.contains(where: \.isWhitespace), !value.contains("\0")
        else { throw ProfileError("Expected one game argument in \(fix.id).") }
      case .registry(let key, let name, let type, let value):
        let prefix = #"HKCU\Software\Wine\AppDefaults\"#
        let allowed =
          key.hasPrefix(prefix)
          || (key == #"HKLM\System\CurrentControlSet\Control"# && name == "ServicesPipeTimeout")
          || (key
            == #"HKLM\Software\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\Rockstar-Games-Launcher.exe"#
            && name == "GlobalFlag")
        guard allowed, !name.isEmpty,
          ![key, name, value].contains(where: {
            $0.contains(where: \.isNewline) || $0.contains("\0")
          }),
          type == "REG_SZ" || (type == "REG_DWORD" && UInt32(value) != nil)
        else { throw ProfileError("Unsupported registry value in \(fix.id).") }
      case .library(let asset, let destination, let format):
        let allowed = [
          "plain/x86_64-windows/d3d11.dll", "plain/x86_64-windows/dxgi.dll", "dxvk/d3d11.dll",
          "dxvk/d3d10core.dll",
        ]
        let parts = destination.split(separator: "/", omittingEmptySubsequences: false)
        guard allowed.contains(asset), format == nil || asset.hasPrefix("plain/x86_64-windows/"),
          !parts.contains(".."), !parts.contains("."),
          !parts.contains(""),
          destination.hasPrefix("windows/system32/") || destination.hasPrefix("Program Files/"),
          parts.last == asset.split(separator: "/").last
        else { throw ProfileError("Unsupported DLL destination in \(fix.id).") }
      }
    }
  }
}

public struct ResolvedGameProfile: Sendable {
  public let game: GameProfile
  public let launchers: [GameProfile]
  public let fingerprint: String
  public var fixes: [ProfileFix] { launchers.flatMap(\.fixes) + game.fixes }
}

public struct ProfileCatalog: Sendable {
  public let root: URL
  public init(root: URL) { self.root = root }
  public static var bundled: ProfileCatalog {
    if let binary = Bundle.main.executableURL {
      let directory = binary.deletingLastPathComponent()
      let candidates = [
        directory.appending(path: "Profiles"),
        directory.deletingLastPathComponent().appending(
          path: "Resources/Tannin_TanninCore.bundle/Contents/Resources/Profiles"),
      ]
      if let root = candidates.first(where: {
        FileManager.default.fileExists(atPath: $0.appending(path: "games").path)
      }) {
        return ProfileCatalog(root: root)
      }
    }
    return ProfileCatalog(root: Bundle.module.resourceURL!.appending(path: "Profiles"))
  }

  public func appIDs() throws -> [String] {
    let directory = root.appending(path: "games")
    return try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil
    )
    .filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }
    .sorted()
  }

  public func load(_ id: String, allowUnresolved: Bool = false) throws -> ResolvedGameProfile {
    try GameProfile.validateAppID(id)
    let game = try read("games/\(id).json")
    guard game.id == id else { throw ProfileError("Game file and Steam app ID differ.") }
    var launchers = [GameProfile]()
    for pin in game.requires {
      let launcher = try read("launchers/\(pin.id)/\(pin.revision).json")
      guard launcher.id == pin.id, launcher.revision == pin.revision,
        launcher.engine == game.engine, launcher.requires.isEmpty
      else {
        throw ProfileError("Launcher pin \(pin.id) does not match its file.")
      }
      launchers.append(launcher)
    }
    let all = launchers + [game]
    let unresolved = all.flatMap(\.unresolved)
    guard allowUnresolved || unresolved.isEmpty else {
      throw ProfileError("Resolve before testing: \(unresolved.joined(separator: ", "))")
    }
    let ids = all.flatMap(\.fixes).map(\.id)
    guard Set(ids).count == ids.count else {
      throw ProfileError("A fix ID is used by more than one recipe.")
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let fingerprint = SHA256.hash(data: try encoder.encode(all)).map { String(format: "%02x", $0) }
      .joined()
    return ResolvedGameProfile(game: game, launchers: launchers, fingerprint: fingerprint)
  }

  private func read(_ relative: String) throws -> GameProfile {
    let recipe = try JSONDecoder().decode(
      GameProfile.self, from: Data(contentsOf: root.appending(path: relative)))
    try recipe.validate()
    return recipe
  }
}

/// Preferences and developer overrides are separate from the versioned catalog.
public struct GameProfileStore: Sendable {
  public let paths: Paths
  public let catalog: ProfileCatalog
  public init(paths: Paths = .live, catalog: ProfileCatalog = .bundled) {
    self.paths = paths
    self.catalog = catalog
  }
  public var root: URL { paths.tannin.appending(path: "Game Profiles") }

  public func effectiveCatalog(_ id: String) throws -> ProfileCatalog {
    try GameProfile.validateAppID(id)
    let pointer = root.appending(path: "drafts/\(id)")
    guard FileManager.default.fileExists(atPath: pointer.path) else { return catalog }
    let path = try String(contentsOf: pointer, encoding: .utf8)
    return ProfileCatalog(root: URL(fileURLWithPath: path))
  }

  public func hasProfile(_ id: String) -> Bool {
    guard let selected = try? effectiveCatalog(id) else { return false }
    return FileManager.default.fileExists(
      atPath: selected.root.appending(path: "games/\(id).json").path)
  }
  public func isEnabled(_ id: String) -> Bool {
    hasProfile(id)
      && !FileManager.default.fileExists(atPath: root.appending(path: "disabled/\(id)").path)
  }

  public func setEnabled(_ enabled: Bool, for id: String) throws {
    try GameProfile.validateAppID(id)
    guard hasProfile(id) else { throw ProfileError("No game profile for \(id).") }
    try writeMarker(enabled ? nil : "Default\n", at: root.appending(path: "disabled/\(id)"))
  }

  public func setDraft(_ draft: URL?, for id: String) throws {
    try GameProfile.validateAppID(id)
    if let draft { _ = try ProfileCatalog(root: draft).load(id) }
    try writeMarker(draft?.standardizedFileURL.path, at: root.appending(path: "drafts/\(id)"))
  }

  func recordFailure(_ step: String?, for id: String) throws {
    try GameProfile.validateAppID(id)
    try writeMarker(step, at: root.appending(path: "failures/\(id)"))
  }

  public func failedStep(for id: String) -> String? {
    guard (try? GameProfile.validateAppID(id)) != nil else { return nil }
    return try? String(contentsOf: root.appending(path: "failures/\(id)"), encoding: .utf8)
  }

  public func failureMessage(for id: String) -> String? {
    guard let step = failedStep(for: id) else { return nil }
    let fix = (try? effectiveCatalog(id).load(id))?.fixes.first { $0.id == step }
    switch fix?.operation {
    case .library: return "Tannin couldn’t prepare the graphics files for this game."
    case .registry: return "Tannin couldn’t update this game’s Wine settings."
    case .argument: return "Tannin couldn’t update the game’s startup arguments."
    case .rdr2Video: return "Tannin couldn’t update RDR2’s video settings."
    default: return "Tannin couldn’t prepare this game’s profile."
    }
  }

  private func writeMarker(_ value: String?, at file: URL) throws {
    let fm = FileManager.default
    if let value {
      try fm.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try value.write(to: file, atomically: true, encoding: .utf8)
    } else if fm.fileExists(atPath: file.path) {
      try fm.removeItem(at: file)
    }
  }
}
