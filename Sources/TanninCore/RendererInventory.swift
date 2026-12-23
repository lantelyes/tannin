import Foundation

/// Counts describe saved Direct3D configurations. A profile requesting Vulkan is
/// not a Direct3D assignment, even if a runner also has D3DMetal installed.
public struct RendererInventory: Sendable {
    public struct Removal: Sendable, Equatable {
        public struct Game: Sendable, Equatable {
            public let id: String
            public let name: String
        }

        public let games: [Game]
        public let version: String
        public let engines: [EngineSpec]

        public func validate(against current: Removal?) throws {
            guard self == current else { throw EngineStoreError.reviewChanged }
        }
    }

    public let counts: [GraphicsLayer: Int]
    public let removal: Removal?

    public init(games: [LibraryGame], engines: [EngineSpec], version: String?,
                profiles: [String: ProfileReadiness], usage: [String: LayerUsage],
                requestsVulkan: (LibraryGame) -> Bool) {
        var totals: [GraphicsLayer: Int] = [:]
        var affected: [Removal.Game] = []
        for game in games where game.install == .installed {
            if let profile = profiles[game.appID], profile != .off, profile != .ready { continue }
            let chosen = game.settings.layer
            if chosen == .automatic, game.is32Bit == nil || requestsVulkan(game) { continue }
            if game.is32Bit == true, [.d3dMetal, .dxvk, .kosmicKrisp].contains(chosen) { continue }
            let last = usage[game.appID]
            func route(_ hasToolkit: Bool) -> GraphicsLayer? {
                GraphicsLayer.drawing(chosen: chosen, is32Bit: game.is32Bit, toolkitAdded: hasToolkit, lastRan: last)
            }
            let withToolkit = route(true)
            let withoutToolkit = route(false)
            if let layer = version != nil ? withToolkit : withoutToolkit {
                totals[layer, default: 0] += 1
            }
            if withToolkit == .d3dMetal, withoutToolkit == .dxmt {
                affected.append(.init(id: game.appID, name: game.name))
            }
        }
        counts = totals
        removal = version.map { Removal(games: affected, version: $0, engines: engines) }
    }
}

/// The importer and drop target share one single-use selection. Invalidate it on
/// dismissal or before a wait, even if the picker finishes after a new sheet opens.
public struct RendererSelection: Sendable {
    public private(set) var ticket = UUID()

    public init() {}

    public static func available(hasWine: Bool, busy: Bool) -> Bool {
        hasWine && !busy
    }

    public mutating func invalidate() {
        ticket = UUID()
    }

    public func accepts(_ ticket: UUID, hasWine: Bool, busy: Bool) -> Bool {
        self.ticket == ticket && Self.available(hasWine: hasWine, busy: busy)
    }

    public mutating func claim(_ ticket: UUID, hasWine: Bool, busy: Bool) -> Bool {
        guard accepts(ticket, hasWine: hasWine, busy: busy) else { return false }
        invalidate()
        return true
    }
}
