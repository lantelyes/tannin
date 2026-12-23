import Foundation

public enum KosmicKrispError: Error, CustomStringConvertible {
    case missingFile(String)
    case noEngine
    case inUse([String])

    public var description: String {
        switch self {
        case let .missingFile(path): return "The KosmicKrisp download is missing \(path)."
        case .noEngine: return "Install Wine before adding KosmicKrisp."
        case let .inUse(games):
            return "Choose another renderer for \(ListFormatter.localizedString(byJoining: games)) before removing KosmicKrisp."
        }
    }
}

/// KosmicKrisp, Mesa's Vulkan driver on Metal 4, with the DXVK that needs it. An optional download: MoltenVK
/// stays the driver for every game that is not set to this renderer.
///
/// Wine loads MoltenVK by name. Its CrossOver changes also let `CX_LIBVULKAN` name another Vulkan library, but
/// only while `CX_ACTIVE_GRAPHICS_BACKEND` is `wined3d`, a value that picks no Direct3D files here. The library
/// named is Khronos's loader, and `VK_DRIVER_FILES` tells the loader to use KosmicKrisp and nothing else.
/// `LayerStore.pluginsText` hands all three to the Steam add-on's launch script.
///
/// DXVK 1.10.3, which comes with Wine, is held back by what MoltenVK lacks. DXVK 3 needs Vulkan 1.3 and more,
/// which KosmicKrisp has once it is patched for `fillModeNonSolid`. The pinned build carries that patch.
public struct KosmicKrisp: Sendable {
    public static let driverVersion = "27.0.0-devel"
    public static let dxvkVersion = "3.1.1"

    public let paths: Paths
    let gameIsRunning: @Sendable () -> Bool
    let disposal: Disposal

    public init(paths: Paths = .live) {
        self.init(paths: paths, gameIsRunning: { WindowsGames.anyRunning(paths: paths) }, disposal: .trash)
    }

    init(paths: Paths, gameIsRunning: @escaping @Sendable () -> Bool, disposal: Disposal) {
        self.paths = paths
        self.gameIsRunning = gameIsRunning
        self.disposal = disposal
    }

    static let pins = [Pins.kosmicKrisp, Pins.kosmicKrispDXVK]
    /// DXVK 3 brings its own `dxgi`. The launch script only copies into `system32`, so there is no 32-bit half.
    static let dxvkFiles = ["d3d9.dll", "d3d10core.dll", "d3d11.dll", "dxgi.dll"]
    static let loaderPath = "driver/lib/libvulkan.1.dylib"
    static let manifestPath = "driver/share/vulkan/icd.d/kosmickrisp_icd.json"
    static let requiredFiles = [loaderPath, "driver/lib/libvulkan_kosmickrisp.dylib", manifestPath] + dxvkFiles.map { "dxvk/\($0)" }

    /// One fixed folder, so the descriptors that name it stay right when a later Tannin replaces what is inside.
    public var root: URL { paths.tannin.appending(path: "KosmicKrisp") }
    private var stampFile: URL { root.appending(path: "installed.txt") }
    /// The hashes of the downloads, so any change of pin counts as an update.
    private static var stamp: String { pins.map(\.sha256).joined(separator: "\n") + "\n" }

    public var isInstalled: Bool { Self.isComplete(root) }
    /// Whether what is installed is what this Tannin would download.
    public var isCurrent: Bool { isInstalled && (try? String(contentsOf: stampFile, encoding: .utf8)) == Self.stamp }

    public static var downloadBytes: Int64 { pins.compactMap(\.size).reduce(0, +) }

    private static func isComplete(_ folder: URL) -> Bool {
        requiredFiles.allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
    }

    private func requireIdle() throws {
        guard !gameIsRunning() else { throw EngineStoreError.gameRunning }
    }

    /// Downloads, checks and unpacks both parts and tells every installed Wine about them. Steam can stay open.
    /// Also replaces an earlier version. If anything fails, what was there before is put back.
    public func install(_ context: WorkContext = .terminal) throws {
        try requireIdle()
        guard !EngineStore(paths: paths).installed().isEmpty else { throw KosmicKrispError.noEngine }
        let fm = FileManager.default
        let downloader = Downloader(paths: paths)
        let driver = try downloader.fetch(Pins.kosmicKrisp, context)
        let dxvk = try downloader.fetch(Pins.kosmicKrispDXVK, context)

        try fm.createDirectory(at: paths.tannin, withIntermediateDirectories: true)
        let staging = paths.tannin.appending(path: ".kosmickrisp-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: staging) }
        let unpacked = staging.appending(path: "unpacked"), ready = staging.appending(path: "ready")
        for folder in [unpacked, ready] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        // bsdtar refuses absolute paths and ".." by default, so an archive cannot write outside `unpacked`.
        for archive in [driver, dxvk] {
            try Shell.check("/usr/bin/tar", ["-xf", archive.path, "-C", unpacked.path], cancellation: context.cancellation)
        }
        func take(_ source: String, as name: String) throws {
            let from = unpacked.appending(path: source)
            guard fm.fileExists(atPath: from.path) else { throw KosmicKrispError.missingFile(source) }
            try fm.moveItem(at: from, to: ready.appending(path: name))
        }
        try take("kosmickrisp", as: "driver")
        try fm.createDirectory(at: ready.appending(path: "dxvk"), withIntermediateDirectories: true)
        for name in Self.dxvkFiles { try take("dxvk-\(Self.dxvkVersion)/x64/\(name)", as: "dxvk/\(name)") }
        try context.cancellation?.check()
        try adopt(ready)
    }

    /// Puts a complete folder in place of what is there and registers it.
    func adopt(_ ready: URL) throws {
        let fm = FileManager.default
        for file in Self.requiredFiles where !fm.fileExists(atPath: ready.appending(path: file).path) {
            throw KosmicKrispError.missingFile(file)
        }
        try Self.stamp.write(to: ready.appending(path: "installed.txt"), atomically: true, encoding: .utf8)
        // The download can take a while, and a game may have been started meanwhile.
        try requireIdle()
        let earlier = paths.tannin.appending(path: ".kosmickrisp-earlier-\(UUID().uuidString)")
        let hadEarlier = fm.fileExists(atPath: root.path)
        if hadEarlier { try fm.moveItem(at: root, to: earlier) }
        do {
            try fm.moveItem(at: ready, to: root)
            try register()
        } catch {
            if fm.fileExists(atPath: root.path) { try? fm.removeItem(at: root) }
            if hadEarlier { try? fm.moveItem(at: earlier, to: root) }
            try? register()
            throw error
        }
        if hadEarlier { try? fm.removeItem(at: earlier) }
    }

    /// Brings every installed Wine's list of renderers in line with whether KosmicKrisp is here.
    private func register() throws {
        for spec in EngineStore(paths: paths).installed() { try LayerStore(paths: paths, spec: spec).writePlugins() }
    }

    /// Games whose launch options ask for KosmicKrisp. Without it they would be left with Wine's own Direct3D,
    /// which is too old for most of them, so it is only removed once there are none.
    public func appIDsUsingIt() -> [String] {
        SteamConfig(paths: paths).allLaunchOptions()
            .filter { GameSettings(parsing: $0.value).layer == .kosmicKrisp }
            .map(\.key).sorted()
    }

    public func remove() throws {
        try requireIdle()
        let games = appIDsUsingIt()
        guard games.isEmpty else {
            let library = LibraryReader(paths: paths).read()
            throw KosmicKrispError.inUse(games.map { library.game($0)?.name ?? "app \($0)" })
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: root.path) { try disposal.run(root) }
        try register()
        for pin in Self.pins {
            let archive = Downloader(paths: paths).destination(for: pin)
            if fm.fileExists(atPath: archive.path) { try disposal.run(archive) }
        }
    }
}
