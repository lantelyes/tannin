import Foundation

public struct LogLine: Sendable, Equatable, Identifiable {
    public enum Level: String, Sendable {
        case info, warning, error
    }

    public let id: Int
    public let time: String
    public let level: Level
    public let source: String
    public let message: String

    public init(id: Int, time: String, level: Level, source: String, message: String) {
        self.id = id
        self.time = time
        self.level = level
        self.source = source
        self.message = message
    }
}

/// Reads the Steam add-on's log. It is the only place that says whether the add-on loaded.
public struct LogReader: Sendable {
    public let paths: Paths

    public init(paths: Paths = .live) { self.paths = paths }

    public var addonLog: URL { paths.notproton.appending(path: "notproton.log") }

    /// Parses lines shaped like `2026-11-17 23:47:02 [notproton] info resolver: 18/18 signatures resolved`.
    static func parse(_ text: String, limit: Int) -> [LogLine] {
        let raw = text.split(separator: "\n", omittingEmptySubsequences: true).suffix(limit)
        var lines: [LogLine] = []
        for (index, line) in raw.enumerated() {
            let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard parts.count == 5, parts[2].hasPrefix("[") else {
                lines.append(LogLine(id: index, time: "", level: .info, source: "", message: String(line)))
                continue
            }
            let level: LogLine.Level = switch parts[3] {
            case "error": .error
            case "warn", "warning": .warning
            default: .info
            }
            let rest = String(parts[4])
            var source = ""
            var message = rest
            if let colon = rest.range(of: ": "), !rest[..<colon.lowerBound].contains(" ") {
                source = String(rest[..<colon.lowerBound])
                message = String(rest[colon.upperBound...])
            }
            lines.append(LogLine(id: index, time: String(parts[1]), level: level, source: source, message: message))
        }
        return lines
    }

    public func recentLines(limit: Int = 400) -> [LogLine] {
        guard let text = try? String(contentsOf: addonLog, encoding: .utf8) else { return [] }
        return Self.parse(text, limit: limit)
    }

    /// True if the add-on's most recent verdict was "hooks installed", false if it gave up, nil if it never ran.
    public func addonLoadedOnLastStart() -> Bool? {
        guard let text = try? String(contentsOf: addonLog, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() {
            if line.contains("install_thread: ready,") { return true }
            if line.contains("installing nothing") { return false }
        }
        return nil
    }

    /// "11.19 (default), 11.17", in the order the Engines & Renderers page lists them.
    static func enginesLine(installed: [EngineSpec], fallback: EngineSpec?) -> String {
        guard !installed.isEmpty else { return "none installed" }
        return installed.map { $0 == fallback && installed.count > 1 ? "\($0.wine) (default)" : $0.wine }.joined(separator: ", ")
    }

    /// "D3DMetal 4.0b3, DXMT 0.80, DXVK 1.10.3", in the order the page lists them. KosmicKrisp is named once it
    /// has been installed.
    static func renderersLine(d3dMetal: String?, kosmicKrisp: KosmicKrispState = .notAdded) -> String {
        let included = "\(d3dMetal.map { "D3DMetal \($0)" } ?? "D3DMetal not added"), DXMT \(LayerStore.dxmtVersion), DXVK \(LayerStore.dxvkVersion)"
        return switch kosmicKrisp {
        case .notAdded: included
        case .updateAvailable: "\(included), KosmicKrisp (earlier version)"
        case .added: "\(included), KosmicKrisp \(KosmicKrisp.driverVersion) with DXVK \(KosmicKrisp.dxvkVersion)"
        }
    }
}

extension LogLine {
    public var text: String {
        [time, level.rawValue.capitalized, source, message].filter { !$0.isEmpty }.joined(separator: "  ")
    }

    /// Only associate an explicit app ID at the beginning of a bridge message with a game.
    public var appID: String? {
        let fields = message.split(separator: " ", maxSplits: 2)
        guard fields.count >= 2, fields[0] == "app", UInt32(fields[1]) != nil else { return nil }
        return String(fields[1])
    }
}

/// Both the profile picker and the report use the saved choice. Only allow known
/// status labels in the report, since a failure reason can include local paths.
public struct ProfileSummary: Equatable, Sendable {
    public enum Selection: String, Sendable {
        case standard = "Off"
        case unavailable = "None"
        case optimized = "On"
    }

    public let selection: Selection
    public let status: String?

    public init(_ readiness: ProfileReadiness?) {
        switch readiness {
        case nil, .off:
            selection = readiness == nil ? .unavailable : .standard
            status = nil
        case .ready:
            selection = .optimized
            status = "Ready"
        case .install, .use, .apply:
            selection = .optimized
            status = "Needs setup"
        case .update:
            selection = .optimized
            status = "Update available"
        case .recover:
            selection = .optimized
            status = "Setup interrupted"
        case .reopen:
            selection = .optimized
            status = "Reopen Steam"
        case .blocked:
            selection = .optimized
            status = "Blocked"
        }
    }
}

/// An immutable view of the current filters and game settings. No raw launch options go in a report.
public struct SteamPlayReport: Sendable {
    public struct Game: Identifiable, Sendable {
        public let id: String
        public let name: String
        let wine: String
        let renderer: String
        let profile: ProfileSummary
        let wantsVulkan: Bool
        let fixedWindow: String?

        public init(id: String, name: String, wine: String, renderer: GraphicsLayer,
                    readiness: ProfileReadiness?, wantsVulkan: Bool, fixedWindow: FixedWindow.Size?) {
            self.id = id
            self.name = name
            self.wine = wine
            self.renderer = renderer.title
            profile = ProfileSummary(readiness)
            self.wantsVulkan = wantsVulkan && readiness == .ready && renderer == .automatic
            self.fixedWindow = fixedWindow?.description
        }
    }

    public let games: [Game]
    public let suggestedGame: String?
    private let header: [String]
    private let lines: [LogLine]

    /// Visible rows in table order, newest first. A selected line takes priority over the other rows.
    public init(version: String, status: TanninStatus, games: [Game], visible: [LogLine], selected: LogLine?) {
        self.games = games
        lines = selected.map { [$0] } ?? visible
        let identifiers = Set(lines.compactMap(\.appID))
        suggestedGame = identifiers.count == 1 ? games.first { identifiers.contains($0.id) }?.id : nil
        let state: String = switch status.steamPlay {
        case .off: "Off"
        case .on: status.addonLoaded.map { $0 ? "Loaded" : "Didn’t load" } ?? "Waiting for Steam"
        case .foreign: "Another tool is installed"
        }
        func versionField(_ value: String?) -> String {
            guard let value, value.range(of: #"^[0-9A-Za-z.+_-]{1,48}$"#, options: .regularExpression) != nil
            else { return "unknown" }
            return value
        }
        header = [
            "Tannin \(versionField(version)) · Steam Play report",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Steam build \(versionField(status.steamBuild)) · \(state)",
            "Steam bridge \(versionField(status.bridgeVersion)) · Default Wine \(versionField(status.engineWine))",
            LogReader.renderersLine(d3dMetal: status.d3dMetalVersion.map { versionField($0) }, kosmicKrisp: status.kosmicKrisp)
        ]
    }

    /// Omit entire messages when they might contain paths, account data or credentials. Only
    /// known Steam Play events may be included. Never infer ownership from adjacent log lines.
    private static let safeEvent = try! NSRegularExpression(
        pattern: #"^(?:app [0-9]{1,10} (?:running|starting(?: with notproton-tannin-[0-9]+)?|exited with status -?[0-9]+)|[0-9]+/[0-9]+ signatures resolved|ready, [0-9]+/[0-9]+ hooks installed|Steam build [0-9]+, signature set [0-9]+|notproton [0-9.]+ starting in steam_osx|wineserver up, bridge steam.exe started|prefix template is older than the runner, rebuilding)$"#)

    static func reportLine(_ line: LogLine) -> String {
        let sources = ["loader", "resolver", "tools", "install_thread", "compat", "launch", "bridge"]
        let source = sources.contains(line.source) ? line.source : "Steam Play"
        let time = line.time.range(of: #"^\d{2}:\d{2}:\d{2}$"#, options: .regularExpression) == nil ? "" : line.time
        let range = NSRange(line.message.startIndex..., in: line.message)
        let allowed = safeEvent.firstMatch(in: line.message, range: range)?.range == range
        let message = allowed ? line.message : "[Message omitted for privacy]"
        return LogLine(id: line.id, time: time, level: line.level, source: source, message: message).text
    }

    /// Only use game-qualified renderer evidence. A Wine log may include unrelated launcher processes.
    static func rendererEvidence(session: String, wineLog: String) -> String? {
        guard let program = LayerUsage.launchedExecutable(in: session),
              wineLog.contains("info:  Game: "),
              let renderer = LayerUsage.reading(wineLog: wineLog, d3dMetalPossible: false, launchedExecutable: program)
        else { return nil }
        return renderer.title
    }

    private func diagnostics(for game: Game, paths: Paths?) -> [String] {
        var renderer: String?
        var display: String?
        if let paths, UInt32(game.id) != nil {
            let environment = EnvironmentCopy(paths: paths).environment(appID: game.id)
            if game.id == "1174180", let drive = environment?.appending(path: "pfx/drive_c") {
                display = try? RDR2Video(drive: drive)?.requestedDisplay
            }
            let wineLog = paths.notproton.appending(path: "launchers/\(game.id)/notproton-wine.log")
            if let file = try? FileHandle(forReadingFrom: wineLog) {
                defer { try? file.close() }
                if let data = try? file.read(upToCount: 2_000_000) {
                    let session = LayerUsage.lastSession(appID: game.id, paths: paths)
                    // RDR2 may start PlayRDR2.exe or Rockstar’s launcher first.
                    if game.id != "1174180" || LayerUsage.launchedExecutable(in: session)?.lowercased() == "rdr2.exe" {
                        renderer = Self.rendererEvidence(session: session, wineLog: String(decoding: data, as: UTF8.self))
                    }
                }
            }
        }
        var result = ["Renderer preference · \(game.renderer)"]
        if game.wantsVulkan { result.append("Next launch · Vulkan from game profile") }
        result.append("Fixed window · \(game.fixedWindow ?? "Off")")
        if game.id == "1174180" {
            result.append("Display requested in game · \(display ?? "Unknown")")
            result.append("Window coverage · Unknown")
        }
        result.append("Game renderer in Wine log · \(renderer ?? "Unknown")")
        return result
    }

    public struct Scope: Hashable, Sendable {
        public let gameID: String?
        public var library = false

        public init(gameID: String?, library: Bool = false) {
            self.gameID = gameID
            self.library = library
        }
    }

    /// Copy only the exact text shown for the current selection. Do not rebuild from live logs.
    public struct Review: Sendable {
        public let scope: Scope
        public let text: String

        public func copy(for current: Scope, using write: (String) -> Bool) -> Bool {
            guard current == scope else { return false }
            return write(text)
        }
    }

    public func review(_ scope: Scope, paths: Paths?) -> Review {
        Review(scope: scope, text: text(gameID: scope.gameID, includeLibrary: scope.library, paths: paths))
    }

    public func text(gameID: String?, includeLibrary: Bool, paths: Paths?) -> String {
        var out = header
        let game = games.first(where: { $0.id == gameID })
        if let game {
            out += ["", "\(game.name) (\(game.id)) · Wine \(game.wine)", "Profile · \(game.profile.selection.rawValue)"]
            if let status = game.profile.status { out.append("Status · \(status)") }
            out += diagnostics(for: game, paths: paths)
        }
        if includeLibrary {
            out += ["", "Other installed games"]
            for other in games where other.id != game?.id {
                out.append("\(other.name) (\(other.id)) · Wine \(other.wine) · \(other.renderer)")
            }
        }
        let relevant = lines.lazy.filter { $0.appID == game?.id }.prefix(60)
        let unit = relevant.count == 1 ? "line" : "lines"
        out += ["", "Steam Play log · \(relevant.count) matching \(unit)"]
        out += relevant.map(Self.reportLine)
        return out.joined(separator: "\n")
    }
}
