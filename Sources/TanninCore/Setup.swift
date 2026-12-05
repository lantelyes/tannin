import Foundation

/// The five steps that take a Mac from nothing to "Windows games install from Steam", in the order the app shows them.
/// Each step's state is read from what is on disk, so setup can be left and picked up again at any point.
public struct Setup: Sendable {
    public enum Step: String, CaseIterable, Sendable, Identifiable {
        case rosetta, steam, engine, bridge, steamPlay

        public var id: String { rawValue }
    }

    public enum State: Sendable, Equatable {
        /// Finished, with a short description of what is in place.
        case done(String)
        /// Can be done now.
        case ready
        /// Needs something else first; the text says what.
        case waiting(String)

        public var isDone: Bool {
            if case .done = self { return true }
            return false
        }
    }

    public let paths: Paths
    /// Where macOS keeps Rosetta once it is installed. Replaceable so tests do not depend on this Mac.
    let rosetta: URL

    public init(paths: Paths = .live) {
        self.init(paths: paths, rosetta: URL(fileURLWithPath: "/Library/Apple/usr/share/rosetta/rosetta"))
    }

    init(paths: Paths, rosetta: URL) {
        self.paths = paths
        self.rosetta = rosetta
    }

    /// The engine the steps are about: the one this Mac already rests on, or the one setup installs on a Mac
    /// that has none.
    var engine: EngineSpec { EngineStore(paths: paths).main() }

    private var runnerIsBuilt: Bool {
        !Runner(paths: paths, spec: engine).verify().contains { $0.state == .broken }
    }

    public func state(of step: Step) -> State {
        let fm = FileManager.default
        switch step {
        case .rosetta:
            return fm.fileExists(atPath: rosetta.path) ? .done("Installed") : .ready
        case .steam:
            return SteamInstall(paths: paths).isInstalled ? .done("In Applications") : .ready
        case .engine:
            let engine = engine
            return Engine(paths: paths, spec: engine).isInstalled ? .done("Wine \(engine.wine)") : .ready
        case .bridge:
            let engine = engine
            guard Engine(paths: paths, spec: engine).isInstalled else { return .waiting("Needs Wine first") }
            let toolkit = GPTK(paths: paths).imported().last
            let linked = D3DMetalLink(paths: paths, spec: engine).linkedVersion()
            if runnerIsBuilt, toolkit == nil || toolkit?.version == linked { return .done("NotProton \(NotProtonKit(paths: paths).version)") }
            return .ready
        case .steamPlay:
            switch SteamAddon(paths: paths).state() {
            case .on: return .done("On")
            case .foreign: return .waiting("Another tool has modified Steam")
            case .off: break
            }
            return Self.required.allSatisfy { state(of: $0).isDone } ? .ready : .waiting("Needs the steps above first")
        }
    }

    public func states() -> [(step: Step, state: State)] {
        Step.allCases.map { ($0, state(of: $0)) }
    }

    /// What Steam Play cannot do without. D3DMetal is not among them, and is not a step at all: it is a renderer,
    /// added on the Engines & Renderers page. Without it games run on DXMT.
    static let required: [Step] = [.rosetta, .steam, .engine, .bridge]

    /// True when everything is in place, whether or not Steam Play has been added to Steam yet.
    public var isReadyForSteamPlay: Bool {
        Self.required.allSatisfy { state(of: $0).isDone }
    }

    // MARK: Doing the steps

    /// Asks macOS to install Rosetta. Apple's licence for it is accepted on the user's behalf, so the app says so
    /// next to the button that starts this.
    public func installRosetta(_ context: WorkContext = .terminal) throws {
        try Shell.check("/usr/sbin/softwareupdate", ["--install-rosetta", "--agree-to-license"],
                        inherit: !context.quiet && context.progress == nil, cancellation: context.cancellation)
    }

    public func installEngine(_ context: WorkContext = .terminal) throws {
        try Engine(paths: paths, spec: engine).install(context)
    }

    /// Downloads the Steam add-on, bridge and Valve's client files, then assembles the runner Steam will launch.
    public func installBridge(_ context: WorkContext = .terminal) throws {
        let kit = NotProtonKit(paths: paths)
        try kit.unpack(context)
        try kit.stage()
        try kit.installValveFiles(context)
        try context.cancellation?.check()
        let engine = engine
        try Runner(paths: paths, spec: engine).build(patch: NtdllPatch(paths: paths, spec: engine))
        // The runner was rebuilt from a fresh copy of the engine, so put the imported D3DMetal back in.
        if let toolkit = try? GPTK(paths: paths).current() {
            try D3DMetalLink(paths: paths, spec: engine).link(toolkit)
        }
        try InstallRecord.write(paths: paths)
    }
}
