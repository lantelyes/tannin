import Foundation

/// Only preferences the player can change. Compatibility fixes and required Wine are never reset.
public enum PersonalSetting: String, CaseIterable, Sendable, Identifiable {
    case renderer = "Renderer"
    case wine = "Wine version"
    case overlay = "Performance overlay"
    case frameCap = "Frame cap"
    case tracing = "Ray tracing"
    case metalFX = "MetalFX upscaling"
    case metal4 = "Metal 4 renderer"
    case scale = "Upscaling"
    case compile = "Background shader compilation"
    case window = "Fixed window"

    public var id: String { rawValue }
}

extension GameEdits {
    public var personalSettings: [PersonalSetting] {
        PersonalSetting.allCases.filter {
            var copy = self
            copy.reset($0)
            return copy.settings.normalized != settings.normalized || copy.wine != wine || copy.window != window
        }
    }

    public mutating func reset(_ field: PersonalSetting) {
        switch field {
        case .renderer: settings.layer = .automatic
        case .wine: if profile != true { wine = nil }
        case .overlay: settings.performanceHUD = nil
        case .frameCap: settings.frameCap = nil
        case .tracing: settings.rayTracing = nil
        case .metalFX: settings.metalFX = nil
        case .metal4: settings.metal4 = nil
        case .scale: settings.upscaling = nil
        case .compile: settings.backgroundEffects = nil
        case .window: window = nil
        }
    }

    public mutating func resetPersonalSettings() {
        for key in PersonalSetting.allCases { reset(key) }
    }

    public mutating func setProfile(_ enabled: Bool) {
        guard originalProfile != nil else { return }
        profile = enabled
        if enabled { wine = originalWine }
    }

    public var wineChanged: Bool { wine != originalWine }
    public var profileChanged: Bool { profile != originalProfile }
    public var editsSteam: Bool { settings.normalized != original || wineChanged }

    /// Only compare the snapshot to the routing state if that is what we are changing.
    public func checkRouting(appID: String, paths: Paths) throws {
        guard profileChanged || editsSteam else { return }
        let store = GameProfileStore(paths: paths)
        if let originalProfile {
            guard store.hasProfile(appID), store.isEnabled(appID) == originalProfile else { throw GameSaveError.conflict }
        }
        let engines = EngineStore(paths: paths)
        if editsSteam, let originalEngine, let current = engines.engine(for: appID), current != originalEngine {
            throw EngineStoreError.reviewChanged
        }
        if wineChanged {
            if let wine, !engines.isInstalled(wine) { throw EngineStoreError.notInstalled(wine.title) }
            let copies = EnvironmentCopy(paths: paths)
            let mapping = ProfileSteamTool(store: store).underlyingTool(SteamConfig(paths: paths).compatTool(appID: appID), for: appID)
            guard profile != true, mapping?.isEmpty != false || EngineSpec.named(tool: mapping ?? "") != nil,
                  engines.pin(appID: appID) == originalWine,
                  engines.engine(for: appID) == originalEngine,
                  engines.defaultEngine() == libraryWine,
                  copies.info(appID: appID) == originalBackup,
                  (copies.environment(appID: appID) != nil) == originalEnvironment else {
                throw EngineStoreError.reviewChanged
            }
        }
    }
}
