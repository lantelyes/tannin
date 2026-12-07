import Foundation
import Testing

@testable import TanninCore

@Suite struct ProfileRoutingTests {
  @Test func changingWinePreservesThePlayersPinAndForeignMapping() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let paths = Paths(home: root)
    let catalog = ProfileCatalog(root: root.appending(path: "catalog"))
    let store = GameProfileStore(paths: paths, catalog: catalog)
    let tool = ProfileSteamTool(store: store)
    let config = SteamConfig(paths: paths, steamIsRunning: { false })
    let game = GameProfile(
      schema: 1, id: "77", title: "Test", revision: 1, engine: EngineSpec.forSetup.build,
      sources: [], requires: [], unresolved: [], fixes: [])
    try ProfileAuthoring.write(game, to: catalog.root.appending(path: "games/77.json"))
    try ProfileAuthoring.write(
      Data(#""InstallConfigStore" { "Software" { "Valve" { "Steam" {} } } }"#.utf8),
      to: paths.steamConfig)
    let script = tool.directory.appending(path: "run")
    try ProfileAuthoring.write(Data("#!/bin/sh\n".utf8), to: script)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    try tool.selectEngine(nil, effective: .forSetup, for: "77", config: config)
    #expect(config.compatTool(appID: "77") == tool.name)
    #expect(tool.underlyingTool(tool.name, for: "77") == nil)
    try tool.selectEngine(.forSetup, effective: .forSetup, for: "77", config: config)
    #expect(tool.underlyingTool(tool.name, for: "77") == EngineSpec.forSetup.toolName)
    try tool.selectEngine(.wine1119, effective: .wine1119, for: "77", config: config)
    #expect(config.compatTool(appID: "77") == EngineSpec.wine1119.toolName)
    try tool.selectEngine(nil, effective: .forSetup, for: "77", config: config)
    try config.setCompatTool(appID: "77", tool: "my-own-tool")
    try tool.restoreRouting("77")
    #expect(config.compatTool(appID: "77") == "my-own-tool")
  }
}
