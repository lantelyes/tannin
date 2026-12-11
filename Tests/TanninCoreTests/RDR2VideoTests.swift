import Foundation
import Testing

@testable import TanninCore

@Suite struct RDR2VideoTests {
  private let panel = CGSize(width: 3024, height: 1964)
  private let fixes: [ProfileFix] = [
    .init(id: "fit", automaticRendererOnly: true, operation: .rdr2Video(setting: .screenHeight)),
  ]

  private func xml(
    width: Int = 3024, height: Int = 1890, windowed: Int = 0, sync: Int = 1, setting: String = "high"
  ) -> Data {
    let text = """
      <?xml version="1.0" encoding="UTF-8"?>
      <rage__fwuiSystemSettingsCollection>
        <graphics><quality>\(setting)</quality></graphics>
        <video>
          <outputIndex value="0" />
          <screenWidth value="\(width)" />
          <screenHeight value="\(height)" />
          <screenHeightWindowed value="800" />
          <windowed value="\(windowed)" />
          <vSync value="\(sync)" />
        </video>
      </rage__fwuiSystemSettingsCollection>
      """
    return Data(text.replacingOccurrences(of: "\n", with: "\r\n").utf8)
  }

  private func withPrefix(_ body: (ProfileRuntime.Context, URL, URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let drive = root.appending(path: "pfx/drive_c")
    let file = drive.appending(
      path: "users/steamuser/Documents/Rockstar Games/Red Dead Redemption 2/Settings/system.xml")
    try FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
    let context = ProfileRuntime.Context(
      root: drive, prefix: root.appending(path: "pfx"), wine: "/usr/bin/false", layers: root,
      environment: ["NOTPROTON_RETINA": "1"], panel: panel)
    try body(context, file, root.appending(path: "state"))
  }

  @Test func restrictTheFixToAutomaticRDR2Launches() throws {
    var game = GameProfile(
      schema: 1, id: "1174180", title: "RDR2", revision: 2, engine: EngineSpec.wine1123.build,
      sources: [], requires: [], unresolved: [], fixes: fixes)
    try game.validate()
    let profile = ResolvedGameProfile(game: game, launchers: [], fingerprint: "test")
    try withPrefix { context, file, _ in
      try ProfileAuthoring.write(xml(), to: file)
      let path = context.prefix.deletingLastPathComponent().path
      let override = try ProfileRuntime.settings(
        profile, environment: ["STEAM_COMPAT_DATA_PATH": path], arguments: ["-dx12"], install: nil)
      #expect(override.skipGraphics && override.values.isEmpty)
      let manual = try ProfileRuntime.settings(
        profile, environment: ["STEAM_COMPAT_DATA_PATH": path, "NOTPROTON_RETINA": "0"],
        arguments: [], install: nil)
      #expect(manual.values.isEmpty)
      #expect(try Data(contentsOf: file) == xml())
    }
    game.id = "123"
    #expect(throws: ProfileError.self) { try game.validate() }
    game.id = "1174180"
    game.fixes[0].automaticRendererOnly = false
    #expect(throws: ProfileError.self) { try game.validate() }
  }

  @Test func waitForCalibrationThenApplyAndRestoreJustOwnedFields() throws {
    try withPrefix { context, file, state in
      let first = try ProfileRuntime.reconcile(fixes, context: context, state: state)
      #expect(first.applied.isEmpty)
      #expect(!FileManager.default.fileExists(atPath: file.path))
      try ProfileAuthoring.write(xml(), to: file)
      for _ in 0..<2 {
        let result = try ProfileRuntime.reconcile(fixes, context: context, state: state)
        #expect(result.applied == ["fit"])
        #expect(try Data(contentsOf: file) == xml(height: 1964))
      }
      try xml(height: 1964, sync: 1, setting: "low").write(to: file)
      _ = try ProfileRuntime.reconcile([], context: context, state: state)
      #expect(try Data(contentsOf: file) == xml(setting: "low"))
    }
  }

  @Test func doNotOverrideLaterPlayerEdits() throws {
    try withPrefix { context, file, state in
      try ProfileAuthoring.write(xml(), to: file)
      _ = try ProfileRuntime.reconcile(fixes, context: context, state: state)
      let edited = xml(width: 1920, height: 1080, sync: 2)
      try edited.write(to: file)
      let result = try ProfileRuntime.reconcile(fixes, context: context, state: state)
      #expect(result.skipped == ["fit"])
      _ = try ProfileRuntime.reconcile([], context: context, state: state)
      #expect(try Data(contentsOf: file) == edited)
    }
  }

  @Test func preserveWindowedAndLowerResolutionsAndExplicitRetinaChoice() throws {
    try withPrefix { context, file, state in
      for data in [xml(windowed: 1, sync: 0), xml(width: 1512, height: 945, sync: 0)] {
        try ProfileAuthoring.write(data, to: file)
        _ = try ProfileRuntime.reconcile(fixes, context: context, state: state)
        #expect(try Data(contentsOf: file) == data)
      }
      let manual = ProfileRuntime.Context(
        root: context.root, prefix: context.prefix, wine: context.wine, layers: context.layers,
        environment: ["NOTPROTON_RETINA": "0"], panel: panel)
      try xml(sync: 0).write(to: file)
      _ = try ProfileRuntime.reconcile(fixes, context: manual, state: state)
      #expect(try Data(contentsOf: file) == xml(sync: 0))
    }
  }

  @Test func observeAlreadyCorrectValuesAndKeepLegacyLedgersReadable() throws {
    struct Legacy: Decodable {
      // Older readers reject any unknown operation in either dictionary.
      enum Operation: Decodable { case argument(value: String) }
      struct Change: Decodable { let operation: Operation }
      let changes: [String: Change]
      let edited: [String: Operation]
    }
    try withPrefix { context, file, state in
      try ProfileAuthoring.write(xml(height: 1964, sync: 0), to: file)
      let flag = ProfileFix(
        id: "flag", automaticRendererOnly: true, operation: .argument(value: "-sgadriver=vulkan"))
      func legacyRead() throws {
        let files = try FileManager.default.contentsOfDirectory(
          at: state.appending(path: "ownership"), includingPropertiesForKeys: nil)
        let url = try #require(files.first { $0.pathExtension == "json" })
        let legacy = try JSONDecoder().decode(Legacy.self, from: Data(contentsOf: url))
        #expect(Array(legacy.changes.keys) == ["flag"])
        #expect(legacy.edited.isEmpty)
      }
      _ = try ProfileRuntime.reconcile(fixes + [flag], context: context, state: state)
      try legacyRead()
      let edited = xml(height: 1890, sync: 1)
      try edited.write(to: file)
      for _ in 0..<2 {
        let result = try ProfileRuntime.reconcile(fixes + [flag], context: context, state: state)
        #expect(result.skipped == ["fit"])
        #expect(try Data(contentsOf: file) == edited)
        try legacyRead()
      }
      _ = try ProfileRuntime.reconcile([], context: context, state: state)
      #expect(try Data(contentsOf: file) == edited)
    }
  }

  @Test func enteringFullscreenAfterWindowedLaunchStillAppliesTheFix() throws {
    try withPrefix { context, file, state in
      try ProfileAuthoring.write(xml(windowed: 1, sync: 0), to: file)
      let first = try ProfileRuntime.reconcile(fixes, context: context, state: state)
      #expect(first.applied.isEmpty)
      try xml(sync: 0).write(to: file)
      _ = try ProfileRuntime.reconcile(fixes, context: context, state: state)
      #expect(try Data(contentsOf: file) == xml(height: 1964, sync: 0))
    }
  }

  @Test func ignoreUnknownFilesAndLinkedDocuments() throws {
    try withPrefix { context, file, state in
      let other = Data(#"<other><video><vSync value="1" /></video></other>"#.utf8)
      try ProfileAuthoring.write(other, to: file)
      _ = try ProfileRuntime.reconcile(fixes, context: context, state: state)
      #expect(try Data(contentsOf: file) == other)
      let fm = FileManager.default
      let outside = context.prefix.appending(path: "unmanaged.xml")
      try xml().write(to: outside)
      try fm.removeItem(at: file)
      try fm.createSymbolicLink(at: file, withDestinationURL: outside)
      _ = try ProfileRuntime.reconcile(fixes, context: context, state: state)
      #expect(try Data(contentsOf: outside) == xml())
    }
  }

  @Test func rollBackIfALaterStepFails() throws {
    try withPrefix { context, file, state in
      try ProfileAuthoring.write(xml(), to: file)
      let failure = ProfileFix(
        id: "missing", automaticRendererOnly: true,
        operation: .library(asset: "missing.dll", destination: "missing.dll"))
      #expect(throws: (any Error).self) {
        try ProfileRuntime.reconcile(fixes + [failure], context: context, state: state)
      }
      #expect(try Data(contentsOf: file) == xml())
    }
  }
}
