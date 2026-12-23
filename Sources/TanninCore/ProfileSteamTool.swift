import Darwin
import Foundation

/// NotProton adopts tools outside its generated list when their manifests select an installed build.
public struct ProfileSteamTool: Sendable {
  public let store: GameProfileStore
  public let spec: EngineSpec
  public init(store: GameProfileStore = .init(), spec: EngineSpec = .forSetup) {
    self.store = store
    self.spec = spec
  }
  public var name: String { "tannin-profiles-" + spec.build }
  var directory: URL { store.paths.steamData.appending(path: "compatibilitytools.d/\(name)") }
  /// The launch script of the NotProton release Tannin installs, which the profile driver is made from.
  static let stockDigest = "8a3ea77a5b1b032cecf10c2c4f29476de14877bd939f10709f5437d835595928"
  /// The same script in earlier releases (1.3.0), which an installed tool may still be stamped with.
  static let earlierStockDigests = ["ea1b381fda293e93bbfb5d96c91e164310db8f16e700fbbaf3a8b93e7b2f6bdf"]

  public static var helper: URL? {
    guard let executable = Bundle.main.executableURL else { return nil }
    if executable.lastPathComponent == "tannin" { return executable }
    let cli = executable.deletingLastPathComponent().deletingLastPathComponent().appending(
      path: "Helpers/tannin")
    return FileManager.default.isExecutableFile(atPath: cli.path) ? cli : nil
  }
  private static let helperDigest = helper.flatMap { try? Hashing.sha256(of: $0) } ?? ""

  var alreadyInstalled: Bool {
    FileManager.default.fileExists(atPath: directory.appending(path: "tannin-profile-version").path)
  }

  public static func installCatalog(store: GameProfileStore = .init(), ids: [String]? = nil) throws
  {
    let all = try ids ?? store.catalog.appIDs()
    var grouped = [String: [String]]()
    for id in all {
      let profile = try store.effectiveCatalog(id).load(id)
      grouped[profile.game.engine, default: []].append(id)
    }
    let engines = EngineStore(paths: store.paths)
    for spec in EngineSpec.all {
      let tool = Self(store: store, spec: spec)
      let games = grouped[spec.build] ?? []
      if engines.isInstalled(spec), !games.isEmpty || (ids == nil && tool.alreadyInstalled) {
        try tool.install(ids: games)
      } else if ids != nil, !games.isEmpty {
        throw ProfileError("Install Wine \(spec.wine) to test this game profile.")
      }
    }
  }

  public static func catalogNeedsInstall(store: GameProfileStore) -> Bool {
    let engines = EngineStore(paths: store.paths)
    let builds = Set(
      ((try? store.catalog.appIDs()) ?? []).compactMap { try? store.catalog.load($0).game.engine })
    return EngineSpec.all.contains { spec in
      let tool = Self(store: store, spec: spec)
      return engines.isInstalled(spec) && (builds.contains(spec.build) || tool.alreadyInstalled)
        && tool.needsInstall
    }
  }

  private var stamp: String {
    let recipes = (try? store.catalog.appIDs().map { try store.catalog.load($0).fingerprint }) ?? []
    let components = ((try? bundledComponents()) ?? []).map { $0.1.sha256 }.sorted()
    return ([Self.stockDigest, Self.helperDigest] + recipes + components).joined(separator: "\n") + "\n"
  }

  public var needsInstall: Bool {
    let fm = FileManager.default
    let marker = directory.appending(path: "tannin-profile-version")
    guard Self.helper != nil, let ids = try? store.catalog.appIDs(),
      !ids.isEmpty || fm.fileExists(atPath: marker.path),
      fm.fileExists(atPath: NotProtonKit(paths: store.paths).payload.appending(path: "run").path)
    else { return false }
    return !payloadIsCurrent(ids: ids)
  }

  private func driverFilesAreUsable(helperDigest: String) -> Bool {
    let fm = FileManager.default
    return ["run", "profile-driver", "tannin"].allSatisfy {
      fm.isExecutableFile(atPath: directory.appending(path: $0).path)
    } && (try? Hashing.sha256(of: directory.appending(path: "tannin"))) == helperDigest
      && ["toolmanifest.vdf", "compatibilitytool.vdf", "build", "flavor"].allSatisfy {
        fm.fileExists(atPath: directory.appending(path: $0).path)
      }
  }

  /// A valid installed helper can keep launching games while shared maintenance is pending.
  var installedDriverIsUsable: Bool {
    let marker = directory.appending(path: "tannin-profile-version")
    guard let stamp = try? String(contentsOf: marker, encoding: .utf8) else { return false }
    let hashes = stamp.split(separator: "\n")
    // 0.9.0 and 0.9.1 recorded the helper first. Newer tools record the bridge digest first.
    guard let first = hashes.first else { return false }
    let isBridge = ([Self.stockDigest] + Self.earlierStockDigests).contains(String(first))
    let helper = isBridge ? hashes.dropFirst().first : first
    guard let helper else { return false }
    return driverFilesAreUsable(helperDigest: String(helper))
  }

  /// Compare only what this game will load. Shared upkeep still checks the whole catalog.
  func installedProfileState(_ profile: ResolvedGameProfile, usesBundledRecipe: Bool) throws -> ProfileReadiness {
    let staged = ProfileCatalog(root: directory.appending(path: "Profiles"))
    if usesBundledRecipe {
      guard let installed = try? staged.load(profile.game.id) else { return .apply }
      if profile.fingerprint != installed.fingerprint { return .update }
    }
    let names = Set(profile.fixes.compactMap { fix -> String? in
      if case .variant(let name, _) = fix.operation { return name }
      return nil
    })
    let fm = FileManager.default
    for name in names {
      let relative = "components/\(name)/component.json"
      let source = store.catalog.root.appending(path: relative)
      // Recipes may also select a variant supplied by Wine rather than a bundled component.
      guard fm.fileExists(atPath: source.path) else { continue }
      let component = try JSONDecoder().decode(Component.self, from: Data(contentsOf: source))
      guard component.name == name, component.engine == spec.build, component.file == "libMoltenVK.dylib" else {
        throw ProfileError("Invalid profile driver \(name).")
      }
      let state = componentState(component, staged: staged)
      if state != .ready { return state }
    }
    return .ready
  }

  private func componentState(_ component: Component, staged: ProfileCatalog) -> ProfileReadiness {
    let file = staged.root.appending(path: "components/\(component.name)/component.json")
    let previous = try? JSONDecoder().decode(Component.self, from: Data(contentsOf: file))
    if previous != component { return .update }
    let tree = store.root.appending(path: "components/\(component.sha256)")
    let variant = store.paths.notproton.appending(path: "variants/\(component.name).conf")
    guard (try? String(contentsOf: variant, encoding: .utf8)) == component.descriptor(tree: tree),
      (try? Hashing.sha256(of: tree.appending(path: component.file))) == component.sha256
    else { return .apply }
    return .ready
  }

  /// NotProton can fall back to an older clone with the same variant name if a rebuild fails.
  func runnerMatchesComponent(_ name: String, root: URL) -> Bool {
    let file = store.catalog.root.appending(path: "components/\(name)/component.json")
    // Variants supplied by Wine have no bundled manifest.
    guard FileManager.default.fileExists(atPath: file.path) else { return true }
    guard let component = try? JSONDecoder().decode(Component.self, from: Data(contentsOf: file)),
      component.name == name, component.engine == spec.build, component.file == "libMoltenVK.dylib"
    else { return false }
    return (try? Hashing.sha256(of: root.appending(path: "lib/\(component.file)"))) == component.sha256
  }

  /// A per-game Wine choice is handled on the game page. Only shared files belong in Steam Play upkeep.
  func payloadIsCurrent(ids: [String]) -> Bool {
    let marker = directory.appending(path: "tannin-profile-version")
    guard (try? String(contentsOf: marker, encoding: .utf8)) == stamp else { return false }
    guard driverFilesAreUsable(helperDigest: Self.helperDigest),
      let components = try? bundledComponents() else { return false }
    let staged = ProfileCatalog(root: directory.appending(path: "Profiles"))
    for (_, component) in components where component.engine == spec.build {
      guard componentState(component, staged: staged) == .ready else { return false }
    }
    return ids.allSatisfy { id in
      guard let bundled = try? store.catalog.load(id) else { return false }
      return (try? staged.load(id).fingerprint) == bundled.fingerprint
    }
  }
  private func shouldRoute(_ id: String, current: String?, fallback: EngineSpec?) throws -> Bool {
    guard try store.effectiveCatalog(id).load(id).game.engine == spec.build else { return false }
    let underlying = underlyingTool(current, for: id)
    return underlying == spec.toolName
      || ((underlying ?? "").isEmpty && fallback == spec)
  }

  func record(_ id: String) -> URL {
    store.root.appending(path: "routing/\(id).json")
  }

  /// A managed tool routes the launch. Keep the player's underlying Wine pin as a separate value.
  public func underlyingTool(_ current: String?, for id: String) -> String? {
    guard EngineSpec.all.contains(where: { current == "tannin-profiles-" + $0.build }) else {
      return current
    }
    guard let data = try? Data(contentsOf: record(id)),
      let value = try? JSONDecoder().decode(String.self, from: data), !value.isEmpty
    else { return nil }
    return value
  }

  func selectEngine(
    _ explicit: EngineSpec?, effective: EngineSpec, for id: String, config: SteamConfig
  ) throws {
    if effective != spec {
      try Self(store: store, spec: effective).selectEngine(
        explicit, effective: effective, for: id, config: config)
      return
    }
    let selected = explicit?.toolName
    let catalog = try store.effectiveCatalog(id)
    if effective == spec,
      FileManager.default.isExecutableFile(atPath: directory.appending(path: "run").path),
      FileManager.default.fileExists(atPath: catalog.root.appending(path: "games/\(id).json").path),
      try catalog.load(id).game.engine == spec.build
    {
      try ProfileAuthoring.write(selected ?? "", to: record(id))
      try config.setCompatTool(appID: id, tool: name)
    } else {
      try config.setCompatTool(appID: id, tool: selected)
      if FileManager.default.fileExists(atPath: record(id).path) {
        try FileManager.default.removeItem(at: record(id))
      }
    }
  }

  private struct Component: Decodable, Equatable {
    var engine: String
    var name: String
    var file: String
    var sha256: String

    func descriptor(tree: URL) -> String {
      "[\(name)]\nlabel = \(name)\nsrc = \(tree.path)\ndst = lib\nbuild = \(engine)\n"
    }
  }
  private func bundledComponents() throws -> [(URL, Component)] {
    let fm = FileManager.default
    let root = store.catalog.root.appending(path: "components")
    guard fm.fileExists(atPath: root.path) else { return [] }
    return try fm.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
    ).map { url in
      (
        url,
        try JSONDecoder().decode(
          Component.self, from: Data(contentsOf: url.appending(path: "component.json")))
      )
    }
  }

  public func install(ids: [String]? = nil, updateMappings: Bool = true) throws {
    let fm = FileManager.default
    let ids = try ids ?? store.catalog.appIDs()
    guard
      !ids.isEmpty
        || fm.fileExists(atPath: directory.appending(path: "tannin-profile-version").path)
    else { return }
    guard let cli = Self.helper else {
      throw ProfileError("The packaged profile helper is missing.")
    }
    if store.paths.steamData.standardizedFileURL == Paths().steamData.standardizedFileURL,
       SteamInstall(paths: store.paths).isRunning() { throw SteamConfigError.steamRunning }
    let source = NotProtonKit(paths: store.paths).payload.appending(path: "run")
    guard try Hashing.sha256(of: source) == Self.stockDigest else {
      throw ProfileError("This profile tool requires NotProton \(Pins.notProtonVersion).")
    }
    let config = SteamConfig(paths: store.paths)
    let mapped = config.compatTools()
    let fallback = EngineStore(paths: store.paths).defaultEngine()
    let active = updateMappings ? try ids.filter { try shouldRoute($0, current: mapped[$0], fallback: fallback) } : []
    let parent = directory.deletingLastPathComponent()
    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
    let staged = parent.appending(path: ".profile-install-\(UUID())")
    try fm.createDirectory(at: staged, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: staged) }
    func text(_ value: String, _ filename: String, executable: Bool = false) throws {
      let file = staged.appending(path: filename)
      try value.write(to: file, atomically: true, encoding: .utf8)
      if executable { try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path) }
    }
    if fm.fileExists(atPath: directory.path),
      !fm.fileExists(atPath: directory.appending(path: "tannin-profile-version").path)
    {
      throw ProfileError("A different compatibility tool occupies \(name).")
    }
    var driver = try String(contentsOf: source, encoding: .utf8)
    let insertion = "export WINEDEBUG=\"${WINEDEBUG:-err+all,fixme-all}\"\nexec 8>&-"
    guard driver.components(separatedBy: insertion).count == 2 else {
      throw ProfileError("Missing profile preparation point in the Wine launch script.")
    }
    let prepare = #"""
      if [ -n "$TANNIN_PROFILE_APP" ] && [ -n "$WINEPREFIX" ]; then
        "$np_tool_dir/tannin" profiles prepare "$TANNIN_PROFILE_APP" --target "${1:-}" || exit 1
      fi
      """#
    driver = driver.replacingOccurrences(of: insertion, with: prepare + "\n" + insertion)
    driver = driver.replacingOccurrences(
      of: #"np_tool_name=$(basename -- "${np_tool_dir:-.}")"#, with: "np_tool_name=" + spec.toolName
    )
    try text(driver, "profile-driver", executable: true)
    try text(
      "#!/bin/sh\nexec \"$(dirname \"$0\")/tannin\" profiles launch -- \"$@\"\n", "run",
      executable: true)
    try text(spec.build + "\n", "build")
    try text("rosetta\n", "flavor")
    try text(
      """
      "manifest"
      {
        "version" "2"
        "commandline" "/run %verb%"
      }

      """, "toolmanifest.vdf")
    try text(
      """
      "compatibilitytools"
      {
        "compat_tools"
        {
          "\(name)"
          {
            "install_path" "."
            "display_name" "Tannin Profiles (Wine \(spec.wine))"
            "from_oslist" "windows"
            "to_oslist" "macos"
          }
        }
      }

      """, "compatibilitytool.vdf")
    try text(stamp, "tannin-profile-version")
    try fm.copyItem(at: cli, to: staged.appending(path: "tannin"))
    try fm.copyItem(at: store.catalog.root, to: staged.appending(path: "Profiles"))
    for (item, c) in try bundledComponents() {
      try GameProfile.validateID(c.name)
      guard c.engine == spec.build else { continue }
      guard c.file == "libMoltenVK.dylib", c.name == item.lastPathComponent,
        c.name.hasPrefix("tannin-"),
        try Hashing.sha256(of: item.appending(path: c.file)) == c.sha256
      else { throw ProfileError("Invalid profile driver \(c.name).") }
      let tree = store.root.appending(path: "components/\(c.sha256)")
      let asset = tree.appending(path: c.file)
      try fm.createDirectory(at: tree, withIntermediateDirectories: true)
      if !fm.fileExists(atPath: asset.path) || (try? Hashing.sha256(of: asset)) != c.sha256 {
        try Data(contentsOf: item.appending(path: c.file)).write(to: asset, options: .atomic)
      }
      try ProfileAuthoring.write(
        Data(c.descriptor(tree: tree).utf8),
        to: store.paths.notproton.appending(path: "variants/\(c.name).conf"))
    }
    if fm.fileExists(atPath: directory.path) {
      guard renameatx_np(AT_FDCWD, staged.path, AT_FDCWD, directory.path, UInt32(RENAME_SWAP)) == 0
      else { throw POSIXError(.EIO) }
    } else {
      try fm.moveItem(at: staged, to: directory)
    }
    for id in active where config.compatTool(appID: id) != name {
      let record = record(id)
      let original = config.compatTool(appID: id) ?? ""
      if !fm.fileExists(atPath: record.path) { try ProfileAuthoring.write(original, to: record) }
      try config.setCompatTool(appID: id, tool: name)
    }
  }

  public func restoreRouting(_ id: String) throws {
    try GameProfile.validateAppID(id)
    let record = record(id)
    guard FileManager.default.fileExists(atPath: record.path) else { return }
    let original = try JSONDecoder().decode(String.self, from: Data(contentsOf: record))
    let config = SteamConfig(paths: store.paths)
    if EngineSpec.all.contains(where: {
      config.compatTool(appID: id) == "tannin-profiles-" + $0.build
    }) {
      try config.setCompatTool(appID: id, tool: original.isEmpty ? nil : original)
    }
    try FileManager.default.removeItem(at: record)
  }
}
