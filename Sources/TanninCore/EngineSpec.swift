import Foundation

/// One Wine engine Tannin has tested: where it comes from, and the names Steam and the add-on know it by.
/// Only engines listed here can be installed. Each has its own pinned download and its own Steam bridge patch.
public struct EngineSpec: Sendable, Hashable, Identifiable {
    /// The winecx-gptk release Tannin installs for this Wine version, e.g. "4.8.11".
    public let version: String
    /// The Wine version it is built on, e.g. "11.19".
    public let wine: String
    public let pin: Pin
    /// The add-on's build name for the runner made from this engine.
    public let build: String
    /// The compatibility tool Steam lists it as. Must start with "notproton".
    public let toolName: String
    /// Added to the names of this engine's per-layer files, so two engines' files never mix.
    let layerSuffix: String
    /// One line on what it is, for the list of engines.
    public let note: String
    /// Releases of this same Wine version that an earlier Tannin installed. A Mac may still be on one until
    /// "Update Steam Play" replaces it; Tannin keeps the Steam bridge patch for each, so games go on running.
    public let earlierVersions: [String]

    public var id: String { wine }
    public var title: String { "Wine \(wine)" }
    /// What Steam shows under Properties, Compatibility.
    public var display: String { "Tannin (Wine \(wine))" }

    public var dxmtVariant: String { "tannin-dxmt\(layerSuffix)" }
    public var plainVariant: String { "tannin-plain\(layerSuffix)" }
    public var dxvkPlugin: String { "NOTPROTON_TANNIN_DXVK\(layerSuffix.uppercased().replacingOccurrences(of: "-", with: "_"))" }

    public var kosmicKrispPlugin: String { dxvkPlugin.replacingOccurrences(of: "DXVK", with: "KOSMICKRISP") }

    public static let wine1123 = EngineSpec(
        version: "4.9.1", wine: "11.23", pin: Pins.engine1123, build: "tannin-1123",
        toolName: "notproton-tannin-1123", layerSuffix: "-1123", note: "The latest version tested with Tannin.",
        earlierVersions: ["4.9.0"]
    )

    /// The names are the ones Tannin 0.2 and 0.3 used, so their installs carry on. Build 4.8.11 took over from
    /// 4.8.3 under the same names, so a game's settings and Steam's choice of tool stay as they are.
    public static let wine1119 = EngineSpec(
        version: "4.8.11", wine: "11.19", pin: Pins.engine1119, build: "tannin-1",
        toolName: "notproton-tannin", layerSuffix: "", note: "The version before it.",
        earlierVersions: ["4.8.3"]
    )

    public static let wine1117 = EngineSpec(
        version: "4.7.4", wine: "11.17", pin: Pins.engine1117, build: "tannin-1117",
        toolName: "notproton-tannin-1117", layerSuffix: "-1117", note: "An older version.",
        earlierVersions: ["4.7.3"]
    )

    /// Every engine this Tannin knows, newest first.
    public static let all: [EngineSpec] = [wine1123, wine1119, wine1117]
    /// What setup installs on a Mac that has no engine yet.
    public static let forSetup = wine1123

    public static func named(tool: String) -> EngineSpec? { all.first { $0.toolName == tool } }

    /// The release of this engine that is on this Mac: its own, or an earlier one of the same Wine version that
    /// has not been replaced yet. Its own when neither is there.
    public func versionOnDisk(_ paths: Paths) -> String {
        func isUnpacked(_ version: String) -> Bool {
            FileManager.default.fileExists(atPath: paths.engines.appending(path: "winecx-\(version)/Wine/lib/wine").path)
        }
        if isUnpacked(version) { return version }
        return earlierVersions.first(where: isUnpacked) ?? version
    }

    /// True when this Mac has an earlier release of this engine and not the one Tannin installs now.
    public func isBehind(_ paths: Paths) -> Bool { versionOnDisk(paths) != version }
}
