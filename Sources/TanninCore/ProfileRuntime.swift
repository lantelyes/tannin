import Darwin
import Foundation

public enum ProfileRuntime {
  public static func appID(environment: [String: String]) -> String? {
    let fallback = environment["STEAM_COMPAT_DATA_PATH"].map {
      URL(fileURLWithPath: $0).lastPathComponent
    }
    for candidate in [environment["STEAM_COMPAT_APP_ID"], environment["SteamAppId"], fallback]
      .compactMap({ $0 })
    {
      if (try? GameProfile.validateAppID(candidate)) != nil { return candidate }
    }
    return nil
  }

  /// Reuse the launcher's override rules when explaining a bundled Vulkan request.
  public static func requestsVulkan(_ id: String, options: String, install: URL?, paths: Paths) -> Bool {
    let store = GameProfileStore(paths: paths)
    guard store.isEnabled(id), let profile = try? store.effectiveCatalog(id).load(id),
          profile.fixes.contains(where: {
            if case let .argument(value) = $0.operation { return value == "-sgadriver=vulkan" }
            return false
          }) else { return false }
    var environment: [String: String] = [:]
    let args = options.split(whereSeparator: \.isWhitespace).map {
      String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }
    for arg in args {
      let pair = arg.split(separator: "=", maxSplits: 1)
      if pair.count == 2 { environment[String(pair[0])] = String(pair[1]) }
    }
    return (try? settings(profile, environment: environment, arguments: args, install: install))?.skipGraphics == false
  }

  /// Caller-owned settings win. A recipe's legacy aliases follow its current variant for this launch only.
  public static func settings(
    _ profile: ResolvedGameProfile, environment: [String: String], arguments: [String],
    install: URL?
  ) throws -> (values: [String: String], skipGraphics: Bool) {
    let variants: [String] = profile.fixes.flatMap { fix -> [String] in
      guard case .variant(let name, let aliases) = fix.operation else { return [] }
      return [name] + (aliases ?? [])
    }
    let flags = try install.map { try commandText($0) } ?? ""
    let tokens = arguments + flags.split(whereSeparator: \.isWhitespace).map(String.init)
    let userAPI = tokens.contains {
      ["-dx12", "-d3d12"].contains($0.lowercased())
        || ($0.lowercased().hasPrefix("-sgadriver=") && $0.lowercased() != "-sgadriver=vulkan")
    }
    let explicit =
      environment["NOTPROTON_ENV_TANNIN_LAYER"].map { !$0.isEmpty } == true
      || EngineSpec.all.contains { environment[$0.dxvkPlugin] == "1" || environment[$0.kosmicKrispPlugin] == "1" }
      || environment["NOTPROTON_RUNNER_VARIANT"].map { !$0.isEmpty && !variants.contains($0) }
        == true
      || userAPI
    var values = [String: String]()
    for fix in profile.fixes where !(explicit && fix.requiresAutomaticRenderer) {
      switch fix.operation {
      case .rdr2Video(.screenHeight):
        if let path = environment["STEAM_COMPAT_DATA_PATH"], !path.isEmpty,
          environment["NOTPROTON_RETINA"] == nil,
          let video = try RDR2Video(drive: URL(fileURLWithPath: path).appending(path: "pfx/drive_c")),
          video.fullscreenHeight(panel: RDR2Video.builtInRetinaPanel) != nil
        {
          values["NOTPROTON_RETINA"] = "1"
          if environment["NOTPROTON_RETINA_DPI"] == nil { values["NOTPROTON_RETINA_DPI"] = "0" }
        }
      case .variant(let name, let aliases):
        let requested = environment["NOTPROTON_RUNNER_VARIANT"] ?? ""
        if requested.isEmpty || aliases?.contains(requested) == true {
          values["NOTPROTON_RUNNER_VARIANT"] = name
        }
      case .environment(let name, let value) where environment[name] == nil: values[name] = value
      default: break
      }
    }
    return (values, explicit)
  }

  static func commandText(_ root: URL) throws -> String {
    let file = try contained("commandline.txt", in: root)
    guard FileManager.default.fileExists(atPath: file.path) else { return "" }
    return try String(contentsOf: file, encoding: .utf8)
  }

  static func contained(_ path: String, in base: URL) throws -> URL {
    let root = base.standardizedFileURL.resolvingSymlinksInPath()
    let target = root.appending(path: path).standardizedFileURL
    let resolved = target.resolvingSymlinksInPath()
    guard resolved.path.hasPrefix(root.path + "/"), resolved.path == target.path else {
      throw ProfileError("Cannot manage linked or external path: \(path)")
    }
    return target
  }

  private struct Change: Codable {
    var operation: ProfileOperation
    var previous: Data?
    var applied: Data
    var pending: Bool?
  }
  private struct Ledger: Codable {
    var changes: [String: Change] = [:]
    var edited: [String: ProfileOperation] = [:]

    // Older helpers decode every entry in changes and edited, even on Default.
    // Keep the newer video operations in separate keys in the same atomic write.
    private enum Keys: CodingKey { case changes, edited, videoChanges, videoEdited }

    init() {}

    init(from decoder: Decoder) throws {
      let fields = try decoder.container(keyedBy: Keys.self)
      changes = try fields.decode([String: Change].self, forKey: .changes)
      edited = try fields.decode([String: ProfileOperation].self, forKey: .edited)
      if let video = try fields.decodeIfPresent([String: Change].self, forKey: .videoChanges) {
        changes.merge(video) { _, new in new }
      }
      if let video = try fields.decodeIfPresent([String: ProfileOperation].self, forKey: .videoEdited) {
        edited.merge(video) { _, new in new }
      }
    }

    func encode(to encoder: Encoder) throws {
      var fields = encoder.container(keyedBy: Keys.self)
      let videoChanges = changes.filter { $0.value.operation.isRDR2Video }
      let videoEdited = edited.filter { $0.value.isRDR2Video }
      try fields.encode(changes.filter { !$0.value.operation.isRDR2Video }, forKey: .changes)
      try fields.encode(edited.filter { !$0.value.isRDR2Video }, forKey: .edited)
      if !videoChanges.isEmpty { try fields.encode(videoChanges, forKey: .videoChanges) }
      if !videoEdited.isEmpty { try fields.encode(videoEdited, forKey: .videoEdited) }
    }
  }

  static func lock<T>(_ file: URL, _ work: () throws -> T) throws -> T {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let fd = open(file.path, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw ProfileError("Couldn’t open the profile lock.") }
    defer { close(fd) }
    guard flock(fd, LOCK_EX) == 0 else { throw ProfileError("Couldn’t lock the profile settings.") }
    defer { _ = flock(fd, LOCK_UN) }
    return try work()
  }

  struct Context {
    let root: URL
    let prefix: URL
    let wine: String
    let layers: URL
    let environment: [String: String]
    var panel: CGSize?

    func registry(_ args: [String]) throws -> ShellResult {
      try Shell.run(
        wine, ["reg"] + args, environment: environment,
        cwd: prefix.appending(path: "drive_c/windows/system32"))
    }
    func current(_ op: ProfileOperation) throws -> Data? {
      switch op {
      case .rdr2Video(let setting):
        return try RDR2Video(drive: root)?.current(setting)
      case .argument:
        let file = try contained("commandline.txt", in: root)
        return FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
      case .library(_, let path, _):
        let file = try contained(path, in: root)
        return FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
      case .registry(let key, let name, _, _):
        let output = try registry(["query", key, "/v", name])
        if !output.ok {
          guard
            output.status == 1
              && (output.stdout + output.stderr).localizedCaseInsensitiveContains("find")
          else {
            throw ProfileError("Wine could not query \(name): \(output.stderr)\(output.stdout)")
          }
          return nil
        }
        for line in output.stdout.components(separatedBy: .newlines) {
          let parts = line.trimmingCharacters(in: .whitespaces).split(
            whereSeparator: \.isWhitespace)
          if parts.count >= 2, parts[0].caseInsensitiveCompare(name) == .orderedSame {
            let type = String(parts[1])
            guard ["REG_DWORD", "REG_SZ"].contains(type), let typeRange = line.range(of: type)
            else { throw ProfileError("Unsupported existing registry type.") }
            var value = String(line[typeRange.upperBound...]).trimmingCharacters(
              in: .whitespacesAndNewlines)
            if type == "REG_DWORD", value.hasPrefix("0x"),
              let number = UInt32(value.dropFirst(2), radix: 16)
            {
              value = String(number)
            }
            return Data((type + "\n" + value).utf8)
          }
        }
        throw ProfileError("Could not read \(name) from Wine’s registry.")
      default: throw ProfileError("Unexpected preparation operation.")
      }
    }
    func desired(_ op: ProfileOperation, current: Data?) throws -> Data? {
      switch op {
      case .rdr2Video(.screenHeight):
        guard environment["NOTPROTON_RETINA"] == "1",
          let height = try RDR2Video(drive: root)?.fullscreenHeight(
            panel: panel ?? RDR2Video.builtInRetinaPanel)
        else { return nil }
        return Data(String(height).utf8)
      case .argument(let value):
        guard let text = String(data: current ?? Data(), encoding: .utf8) else {
          throw ProfileError("Cannot read commandline.txt.")
        }
        if text.split(whereSeparator: \.isWhitespace).contains(Substring(value)) { return current! }
        let newline = text.contains("\r\n") ? "\r\n" : "\n"
        return Data(
          (text + (text.isEmpty || text.hasSuffix("\n") ? "" : newline) + value + newline).utf8)
      case .library(let asset, _, let format):
        let data = try Data(contentsOf: contained(asset, in: layers))
        if format == .wineNative { return try BuiltinMark.nativePrefixCopy(data, name: asset) }
        return data
      case .registry(_, _, let type, let value): return Data((type + "\n" + value).utf8)
      default: throw ProfileError("Unexpected preparation operation.")
      }
    }
    func put(_ value: Data?, operation: ProfileOperation) throws {
      switch operation {
      case .registry(let key, let name, _, _):
        var args = ["delete", key, "/v", name, "/f"]
        if let value, let text = String(data: value, encoding: .utf8),
          let split = text.firstIndex(of: "\n")
        {
          args = [
            "add", key, "/v", name, "/t", String(text[..<split]), "/d",
            String(text[text.index(after: split)...]), "/f",
          ]
        }
        let result = try registry(args)
        guard result.ok else {
          throw ProfileError("Couldn’t update \(name): \(result.stderr)\(result.stdout)")
        }
      case .rdr2Video(let setting):
        guard let value, let video = try RDR2Video(drive: root) else {
          throw ProfileError("RDR2 video settings are unavailable.")
        }
        try video.replace(setting, with: value)
      case .argument, .library:
        let relative: String
        if case .library(_, let dest, _) = operation {
          relative = dest
        } else {
          relative = "commandline.txt"
        }
        let file = try contained(relative, in: root)
        if let value {
          try ProfileAuthoring.write(value, to: file)
        } else if FileManager.default.fileExists(atPath: file.path) {
          try FileManager.default.removeItem(at: file)
        }
      default: throw ProfileError("Unexpected preparation operation.")
      }
    }
  }

  static func reconcile(
    _ fixes: [ProfileFix], context: Context, state: URL, deferLibraries: Bool = false
  ) throws -> (
    applied: [String], skipped: [String]
  ) {
    // A rebuilt prefix can occupy the same path as an earlier installation. Keep its
    // ownership independent while sharing one lock for aliases of the same directory.
    let physical = context.root.standardizedFileURL.resolvingSymlinksInPath()
    let attributes = try FileManager.default.attributesOfItem(atPath: physical.path)
    guard let volume = attributes[.systemNumber] as? NSNumber,
      let inode = attributes[.systemFileNumber] as? NSNumber
    else {
      throw ProfileError("Couldn’t identify the game or Wine environment.")
    }
    let key = "\(volume.uint64Value)-\(inode.uint64Value)"
    let file = state.appending(path: "ownership/\(key).json")
    return try lock(file.appendingPathExtension("lock")) {
      let fm = FileManager.default
      var ledger =
        fm.fileExists(atPath: file.path)
        ? try JSONDecoder().decode(Ledger.self, from: Data(contentsOf: file)) : Ledger()
      let wanted = Dictionary(uniqueKeysWithValues: fixes.map { ($0.id, $0.operation) })
      let before = ledger
      var currentFix: String?
      var undo: [(operation: ProfileOperation, previous: Data?, expected: Data?)] = []
      func replace(_ value: Data?, previous: Data?, operation: ProfileOperation) throws {
        undo.append((operation, previous, value))
        try context.put(value, operation: operation)
      }
      var applied = [String]()
      var skipped = [String]()
      func save() throws { try ProfileAuthoring.write(ledger, to: file) }
      // Undo later argument appends first so an untouched file recovers its exact original bytes.
      do {
        let previousIDs = ledger.changes.keys.sorted {
          (ledger.changes[$0]?.applied.count ?? 0) > (ledger.changes[$1]?.applied.count ?? 0)
        }
        for id in previousIDs {
          currentFix = id
          guard let change = ledger.changes[id], wanted[id] != change.operation else { continue }
          if deferLibraries, case .library = change.operation { continue }
          let now = try context.current(change.operation)
          if now == change.applied, change.previous != change.applied {
            try replace(change.previous, previous: now, operation: change.operation)
          } else if case .argument(let flag) = change.operation, let now,
            let text = String(data: now, encoding: .utf8)
          {
            let lines = text.components(separatedBy: "\n")
            if lines.filter({ $0.trimmingCharacters(in: .whitespacesAndNewlines) == flag }).count
              == 1
            {
              let kept = lines.filter { $0.trimmingCharacters(in: .whitespacesAndNewlines) != flag }
                .joined(separator: "\n")
              try replace(Data(kept.utf8), previous: now, operation: change.operation)
            }
          }
          if now != change.applied, change.pending != true {
            switch change.operation {
            case .library, .registry, .rdr2Video: ledger.edited[id] = change.operation
            default: break
            }
          }
          ledger.changes[id] = nil
          try save()
        }
        for fix in fixes {
          if deferLibraries, case .library = fix.operation { continue }
          currentFix = fix.id
          let op = fix.operation
          let now = try context.current(op)
          // The game generates system.xml during its first start.
          if case .rdr2Video = op, now == nil { continue }
          if let change = ledger.changes[fix.id] {
            if now == change.applied {
              if change.pending == true {
                ledger.changes[fix.id]?.pending = false
                try save()
              }
              applied.append(fix.id)
              continue
            }
            if case .argument(let flag) = op, let now,
              let text = String(data: now, encoding: .utf8),
              text.split(whereSeparator: \.isWhitespace).contains(Substring(flag))
            {
              applied.append(fix.id)
              continue
            }
            if change.pending == true, now == change.previous {
              try replace(change.applied, previous: now, operation: op)
              ledger.changes[fix.id]?.pending = false
              try save()
              applied.append(fix.id)
              continue
            }
            ledger.edited[fix.id] = op
            ledger.changes[fix.id] = nil
            try save()
          }
          if ledger.edited.values.contains(where: { $0.hasSameTarget(as: op) }) {
            skipped.append(fix.id)
            continue
          }
          guard let target = try context.desired(op, current: now) else { continue }
          if op.isRDR2Video, target == now {
            // Observe an already-correct setting without writing or claiming it.
            // A subsequent in-game edit must win on the next launch.
            ledger.changes[fix.id] = Change(
              operation: op, previous: now, applied: target, pending: false)
            try save()
          } else if target != now {
            ledger.changes[fix.id] = Change(
              operation: op, previous: now, applied: target, pending: true)
            try save()
            try replace(target, previous: now, operation: op)
            ledger.changes[fix.id]?.pending = false
            try save()
          }
          applied.append(fix.id)
        }
        return (applied, skipped)
      } catch {
        for change in undo.reversed() {
          if try context.current(change.operation) == change.expected {
            try context.put(change.previous, operation: change.operation)
          }
        }
        ledger = before
        try save()
        throw ProfileStepFailure(id: currentFix, underlying: error)
      }
    }
  }

  public static func prepare(
    id: String, store: GameProfileStore, environment: [String: String], target: String
  ) throws {
    try GameProfile.validateAppID(id)
    do {
      try prepareLaunch(id: id, store: store, environment: environment, target: target)
      try store.recordFailure(nil, for: id)
    } catch {
      let step = (error as? ProfileStepFailure)?.id
      try? store.recordFailure(step ?? "preparation", for: id)
      throw error
    }
  }

  private struct ProfileStepFailure: Error, CustomStringConvertible {
    let id: String?
    let underlying: Error
    var description: String { "Profile step \(id ?? "preparation") failed: \(underlying)" }
  }

  private static func prepareLaunch(
    id: String, store: GameProfileStore, environment: [String: String], target: String
  ) throws {
    guard let prefixPath = environment["WINEPREFIX"], let wine = environment["WINELOADER"],
      let installPath = environment["STEAM_COMPAT_INSTALL_PATH"], !installPath.isEmpty,
      let spec = EngineSpec.all.first(where: { $0.build == environment["TANNIN_PROFILE_BUILD"] })
    else {
      throw ProfileError("Missing Steam or Wine launch context.")
    }
    let prefix = URL(fileURLWithPath: prefixPath)
    let game = URL(fileURLWithPath: installPath)
    let catalog = try store.effectiveCatalog(id)
    let profile = store.isEnabled(id) ? try catalog.load(id) : nil
    if let profile, environment["TANNIN_PROFILE_DIGEST"] != profile.fingerprint {
      throw ProfileError("The draft changed during launch. Press Play again.")
    }
    let all = profile?.fixes ?? []
    let skip = environment["TANNIN_PROFILE_SKIP_GRAPHICS"] == "1"
    let enabled = all.filter { !($0.requiresAutomaticRenderer && skip) }
    let skipped = all.filter { $0.requiresAutomaticRenderer && skip }.map(\.id)
    var args = [ProfileFix]()
    var files = [ProfileFix]()
    var ephemeral = [String]()
    var overridden = [String]()
    for fix in enabled {
      switch fix.operation {
      case .argument: args.append(fix)
      case .library, .registry, .rdr2Video: files.append(fix)
      case .environment(let name, let value):
        if environment[name] == value {
          ephemeral.append(fix.id)
        } else {
          overridden.append(fix.id)
        }
      case .variant(let name, _):
        if environment["NOTPROTON_RUNNER_VARIANT"] == name {
          guard let root = environment["CX_ROOT"],
            root.contains("+" + name + "@") || root.contains("+" + name + "+"),
            ProfileSteamTool(store: store, spec: spec).runnerMatchesComponent(
              name, root: URL(fileURLWithPath: root))
          else {
            throw ProfileStepFailure(
              id: fix.id,
              underlying: ProfileError("Wine could not load the selected runner variant."))
          }
          ephemeral.append(fix.id)
        } else {
          overridden.append(fix.id)
        }
      }
    }
    let layers = LayerStore(paths: store.paths, spec: spec).root
    let prefixContext = Context(
      root: prefix.appending(path: "drive_c"), prefix: prefix, wine: wine, layers: layers,
      environment: environment)
    let gameContext = Context(
      root: game, prefix: prefix, wine: wine, layers: layers, environment: environment)
    let installer =
      target.lowercased().contains("installscript") || target.lowercased().contains("legacycompat")
      || target.lowercased().contains("setup.exe")
    // Steam evaluates the install script before the first game launch. Wine then refreshes
    // system32 for the selected runner. Stage the game and launcher DLLs after that refresh.
    let pf = try reconcile(
      files, context: prefixContext, state: store.root, deferLibraries: installer)
    if installer { return }
    let gf = try reconcile(args, context: gameContext, state: store.root)
    guard let profile else { return }
    let receipt = ProfileReceipt(
      appID: id, launch: UUID(), date: Date(), fingerprint: profile.fingerprint,
      draft: catalog.root.standardizedFileURL != store.catalog.root.standardizedFileURL,
      complete: true, applied: pf.applied + gf.applied + ephemeral,
      skipped: pf.skipped + gf.skipped + overridden + skipped, engine: spec.build,
      skipReasons: Dictionary(
        uniqueKeysWithValues:
          skipped.map { ($0, "Explicit renderer or game API") }
          + overridden.map { ($0, "Another launch setting is active") }
          + (pf.skipped + gf.skipped).map { ($0, "Player edited this setting") }))
    try ProfileAuthoring.write(receipt, to: store.root.appending(path: "launches/\(id).json"))
  }
}
