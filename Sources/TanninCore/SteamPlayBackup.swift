import Darwin
import Foundation

/// A bridge upgrade also replaces generated runners and profile drivers. Keep their previous
/// contents until the add-on and install record agree, including across an interrupted update.
struct SteamPlayBackup {
    let paths: Paths
    private let fm = FileManager.default
    private var directory: URL { paths.kit.appending(path: ".steam-play-recovery") }
    var exists: Bool { fm.fileExists(atPath: directory.path) }

    private func files(engines: [EngineSpec], updating: [EngineSpec], addonEnabled: Bool) -> [String: URL] {
        let kit = NotProtonKit(paths: paths)
        var result = [
            "kit-version": kit.versionNote,
            "kit-payload": kit.folder(of: Pins.notProtonVersion),
            "install-record": paths.installRecord,
        ]
        if engines.contains(.wine1123) {
            let config = SteamConfig(paths: paths)
            // Earlier trial journals used this key for the active Steam account.
            if let active = try? config.localConfig() { result["local-config"] = active }
            for (id, file) in config.accountConfigs { result["account-" + id] = file }
        }
        for name in NotProtonKit.stagedItems + ["tools", "variants", "plugins"] {
            result["shared-" + name] = paths.notproton.appending(path: name)
        }
        for engine in engines {
            let runner = Runner(paths: paths, spec: engine)
            result["runner-" + engine.build] = runner.root
            result["defaults-" + engine.build] = runner.defaultsFile
            let tool = ProfileSteamTool(store: GameProfileStore(paths: paths), spec: engine)
            result["profile-" + engine.build] = tool.directory
        }
        for engine in updating {
            result["engine-" + engine.build] = Engine.root(paths: paths, version: engine.version)
            result["patch-" + engine.build] = NtdllPatch.folder(paths: paths, version: engine.version)
            result["layers-" + engine.build] = LayerStore.root(paths: paths, version: engine.version)
        }
        if addonEnabled {
            let addon = SteamAddon(paths: paths)
            result["steam-addon"] = addon.installedLibrary
            result["addon-version"] = addon.versionNote
            result["steam-plist"] = paths.steamInfoPlist
            result["steam-executable"] = paths.steamMacOS.appending(path: "steam_osx")
            result["steam-signature"] = paths.steamApp.appending(path: "Contents/_CodeSignature")
        }
        return result
    }

    func save(engines: [EngineSpec], updating: [EngineSpec], addonEnabled: Bool) throws {
        let staging = paths.kit.appending(path: ".saving-\(UUID())")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        let entries = files(engines: engines, updating: updating, addonEnabled: addonEnabled)
        for (key, url) in entries where fm.fileExists(atPath: url.path) {
            try clone(url, to: staging.appending(path: key))
        }
        // A listed file without a saved copy was absent before the update.
        try JSONEncoder().encode(entries.keys.sorted()).write(to: staging.appending(path: "entries.json"))
        try fm.moveItem(at: staging, to: directory)
    }

    func restore() throws {
        let entries = files(engines: EngineSpec.all, updating: EngineSpec.all, addonEnabled: true)
        let keys = try JSONDecoder().decode([String].self, from: Data(contentsOf: directory.appending(path: "entries.json")))
        for key in keys {
            guard let live = entries[key] else { throw CocoaError(.fileReadCorruptFile) }
            let previous = directory.appending(path: key)
            if fm.fileExists(atPath: previous.path) {
                try fm.createDirectory(at: live.deletingLastPathComponent(), withIntermediateDirectories: true)
                let temporary = live.deletingLastPathComponent().appending(path: ".restore-\(UUID())")
                defer { try? fm.removeItem(at: temporary) }
                try clone(previous, to: temporary)
                if fm.fileExists(atPath: live.path) {
                    guard renameatx_np(AT_FDCWD, temporary.path, AT_FDCWD, live.path, UInt32(RENAME_SWAP)) == 0 else {
                        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                    }
                } else {
                    try fm.moveItem(at: temporary, to: live)
                }
            } else if fm.fileExists(atPath: live.path) {
                try fm.removeItem(at: live)
            }
        }
        try finish()
    }

    func finish() throws {
        let retired = paths.kit.appending(path: ".finished-\(UUID())")
        try fm.moveItem(at: directory, to: retired)
        try? fm.removeItem(at: retired)
    }

    private func clone(_ source: URL, to destination: URL) throws {
        try Shell.check("/bin/cp", ["-cR", source.path, destination.path])
    }
}
