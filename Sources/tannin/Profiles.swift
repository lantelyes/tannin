import ArgumentParser
import Darwin
import Foundation
import TanninCore

struct ProfilesCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "profiles", abstract: "Create, try, and install local game profiles.",
    subcommands: [
      Import.self, Validate.self, Activate.self, End.self, Verify.self, Promote.self, Install.self,
      Restore.self, Launch.self, Prepare.self,
    ])
  static func url(_ path: String) -> URL {
    URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
  }
  struct Import: ParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "import", abstract: "Import a Highball recipe into a new local draft directory.")
    @Argument var url: String
    @Option var app: String
    @Option var into: String
    func run() throws {
      guard let source = URL(string: url) else { throw ValidationError("Invalid URL.") }
      try ProfileAuthoring.importHighball(
        source, appID: app, destination: ProfilesCommand.url(into))
      let draft = try ProfileCatalog(root: ProfilesCommand.url(into)).load(
        app, allowUnresolved: true)
      print("Imported \(draft.game.title).")
      for recipe in draft.launchers + [draft.game] {
        for issue in recipe.unresolved { print("\(recipe.id): \(issue)") }
      }
    }
  }
  struct Validate: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Validate a game recipe and its pinned launchers.")
    @Argument var app: String
    @Option var catalog: String?
    @Flag(help: "Also validate the publication history for this revision.") var history = false
    func run() throws {
      let source = catalog.map { ProfileCatalog(root: ProfilesCommand.url($0)) } ?? .bundled
      let r = try source.load(app)
      if history { _ = try source.history(for: app, through: r.game.revision) }
      print("\(r.game.title) \(r.fingerprint)")
    }
  }
  struct Activate: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Select a developer draft for the next launch of one game.")
    @Argument var app: String
    @Option var draft: String
    func run() throws {
      try GameProfileStore().setDraft(ProfilesCommand.url(draft), for: app)
      print(
        "Draft active for \(app). Install its tool once with Steam closed: tannin profiles install \(app)"
      )
    }
  }
  struct End: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Return to the bundled recipe on the next launch.")
    @Argument var app: String
    func run() throws { try GameProfileStore().setDraft(nil, for: app) }
  }
  struct Verify: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract:
        "Record your observed fresh or relaunch gameplay test against the last Steam launch.")
    @Argument var app: String
    @Argument var stage: String
    func run() throws { try ProfileAuthoring.attest(app, store: GameProfileStore(), stage: stage) }
  }
  struct Promote: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Copy an exactly tested game and pinned launchers into a local catalog.")
    @Argument var app: String
    @Option var draft: String
    @Option var into: String
    func run() throws {
      try ProfileAuthoring.promote(
        app, draft: .init(root: ProfilesCommand.url(draft)),
        into: .init(root: ProfilesCommand.url(into)))
    }
  }
  struct Install: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Register the profile compatibility tool. Quit Steam first.")
    @Argument var apps: [String] = []
    func run() throws { try ProfileSteamTool.installCatalog(ids: apps.isEmpty ? nil : apps) }
  }
  struct Restore: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Restore the previous Steam tool choice for this game. Quit Steam first.")
    @Argument var app: String
    func run() throws { try ProfileSteamTool().restoreRouting(app) }
  }
  struct Launch: ParsableCommand {
    static let configuration = CommandConfiguration(shouldDisplay: false)
    @Argument(parsing: .captureForPassthrough) var arguments: [String]
    func run() throws {
      let args = arguments.first == "--" ? Array(arguments.dropFirst()) : arguments
      guard let tool = Bundle.main.executableURL?.deletingLastPathComponent(), let verb = args.first
      else { throw ValidationError("Missing tool context.") }
      let env = ProcessInfo.processInfo.environment
      let store = GameProfileStore()
      if ["run", "waitforexitandrun"].contains(verb),
        let id = ProfileRuntime.appID(environment: env)
      {
        let engine = try String(contentsOf: tool.appending(path: "build"), encoding: .utf8)
          .trimmingCharacters(in: .whitespacesAndNewlines)
        setenv("TANNIN_PROFILE_BUILD", engine, 1)
        setenv("TANNIN_PROFILE_APP", id, 1)
        if store.isEnabled(id) {
          let recipe = try store.effectiveCatalog(id).load(id)
          guard recipe.game.engine == engine else {
            throw ProfileError("The recipe requires another Wine engine.")
          }
          let config = try ProfileRuntime.settings(
            recipe, environment: env, arguments: args,
            install: env["STEAM_COMPAT_INSTALL_PATH"].map(ProfilesCommand.url))
          for (name, value) in config.values { setenv(name, value, 1) }
          setenv("TANNIN_PROFILE_SKIP_GRAPHICS", config.skipGraphics ? "1" : "0", 1)
          setenv("TANNIN_PROFILE_DIGEST", recipe.fingerprint, 1)
        }
      }
      let driver = tool.appending(path: "profile-driver").path
      let argv = ([driver] + args).map { strdup($0) } + [nil]
      defer { for pointer in argv { free(pointer) } }
      _ = argv.withUnsafeBufferPointer { execv(driver, $0.baseAddress!) }
      throw ProfileError(
        "Couldn’t start the game compatibility tool: \(String(cString:strerror(errno)))")
    }
  }
  struct Prepare: ParsableCommand {
    static let configuration = CommandConfiguration(shouldDisplay: false)
    @Argument var app: String
    @Option var target: String = ""
    func run() throws {
      try ProfileRuntime.prepare(
        id: app, store: GameProfileStore(), environment: ProcessInfo.processInfo.environment,
        target: target)
    }
  }
}
