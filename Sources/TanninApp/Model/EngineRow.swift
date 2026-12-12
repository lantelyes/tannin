import TanninCore

/// One line of the Engine page's list of Wine engines.
struct EngineRow: Equatable, Identifiable {
    var spec: EngineSpec
    var isInstalled: Bool
    var isDefault: Bool
    /// Installed games that run on it: those pinned to it, and for the default those that follow the default.
    var games: [String]
    var size: Int64?

    var id: String { spec.id }
}

/// A Wine engine that is downloading or paused.
struct EngineProgress: Equatable {
    var spec: EngineSpec
    var download: DownloadProgress?
    var isPaused = false

    /// The Engines page already labels each version. A game page also needs to identify the transfer target.
    func caption(includeVersion: Bool = false) -> String {
        let label: String
        if download?.isVerifying == true {
            return includeVersion ? "Verifying and unpacking \(spec.title)…" : "Verifying and unpacking the download…"
        } else if isPaused {
            label = includeVersion ? "\(spec.title) paused" : "Paused"
        } else {
            label = includeVersion ? "Downloading \(spec.title)" : "Downloading"
        }
        guard let download else { return isPaused ? label : "\(label)…" }
        let amount = download.total.map { "\(download.received.megabytes) of \($0.megabytes)" } ?? download.received.megabytes
        return "\(label) · \(amount)"
    }

    /// How far along it is, while there is a bar to draw.
    var fraction: Double? {
        guard let fraction = download?.fraction, download?.isVerifying == false || isPaused else { return nil }
        return fraction
    }
}

extension EngineSpec {
    /// "461 MB", for an engine that is not installed.
    var downloadSize: String { (pin.size ?? 0).megabytes }
}

/// Which Wine engine one game uses.
struct GameEngine: Equatable {
    /// The engine it is pinned to, or nil when it follows the default.
    var pin: EngineSpec?
    /// The engine it really runs on.
    var runsOn: EngineSpec
    /// False when it is pinned to an engine that has been removed.
    var pinIsInstalled: Bool { pin == nil || pin == runsOn }
}
