import AppKit
import Observation
import TanninCore

/// What the app shows and the actions it can take. The core library blocks while it works,
/// so every call into it runs off the main actor and the results are brought back here.
@Observable @MainActor
final class AppModel {
    private(set) var status: TanninStatus?
    private(set) var library = Library.empty
    private(set) var logLines: [LogLine] = []
    private(set) var setup: [Setup.Step: Setup.State] = [:]
    private(set) var setupDownloadBytes: [Setup.Step: Int64] = [:]
    /// The setup step that is running or paused, if any.
    private(set) var setupProgress: SetupProgress?
    /// The setup step that stopped, shown in the setup window where its progress was.
    private(set) var setupFailure: SetupFailure?
    /// How adding Steam Play from the setup window is going.
    private(set) var steamPlayAdd = SteamPlayAdd.idle
    /// The seven pictures across the top of the setup window, in order, once every one of them is on this Mac.
    /// Nil until then, so they arrive together or not at all.
    private(set) var setupArt: [CGImage]?
    /// The one read of those pictures that is under way, if any.
    private var setupArtLoad: Task<Void, Never>?
    /// What an earlier Tannin installed that this one would bring up to date.
    private(set) var upkeep: [Upkeep.Item] = []
    private(set) var upkeepProgress: UpkeepProgress?
    /// The download "Update Steam Play" is on, while it is downloading.
    private(set) var upkeepTransfer = UpkeepTransfer()
    /// What "Update Steam Play" still has to download.
    private(set) var upkeepDownloadBytes: Int64 = 0
    /// Which graphics layer each installed game last ran on, where its log says.
    private(set) var layerUsage: [String: LayerUsage] = [:]
    /// The Wine engine's size on disk, worked out once.
    private(set) var engineSize: Int64?
    /// The Wine engines Tannin knows, installed or not.
    private(set) var engines: [EngineRow] = []
    /// The engine that is downloading or paused, if any.
    private(set) var engineProgress: EngineProgress?
    /// Which Wine engine each installed game uses.
    private(set) var gameEngines: [String: GameEngine] = [:]
    private(set) var profileReadiness: [String: ProfileReadiness] = [:]
    private(set) var profileSetupID: String?
    private(set) var profileStage: ProfileSetupStage?
    private(set) var profileDownload: DownloadProgress?
    enum ProfileIssue { case download, setup }
    private(set) var profileIssues: [String: ProfileIssue] = [:]
    /// The copy of each game's Windows environment, where one has been made.
    private(set) var environmentCopies: [String: EnvironmentCopy.Info] = [:]
    /// Games moved to another Wine version since the app opened, for the notice on their page.
    private(set) var recentlyMoved: Set<String> = []
    private var engineSizes: [String: Int64] = [:]
    /// The fixed window each game is set to run in, for those that have one.
    private(set) var fixedWindows: [String: FixedWindow.Size] = [:]
    /// Games that have a Windows environment, which is where a fixed window is kept.
    private(set) var gamesWithEnvironment: Set<String> = []
    var runningGames: Set<String> = []
    /// Games whose last start was refused the screen size they asked for.
    private(set) var refusedScreenSize: Set<String> = []
    /// Games whose last start asked for Direct3D 12 while D3DMetal was not on the Mac, and drew nothing.
    private(set) var neededDirect3D12: Set<String> = []
    /// A plain description of the action in progress, or nil.
    var activity: String?
    private(set) var errorMessage: String?
    /// What could not be done, as the alert's title. The reason is `errorMessage`.
    private(set) var errorTitle = ""
    /// One flag per window, so a failure is reported once, in the window the user is looking at.
    var isShowingErrorInMain = false
    var isShowingErrorInSetup = false
    var selection: SidebarSelection? {
        didSet {
            if case .game(let id) = selection { lastGameID = id }
        }
    }
    var lastGameID: String?
    var gamePanel: GamePanel?
    var showRegistrationReview = false
    var focusSearch = false
    var reportGameID: String?
    var search = ""
    var isShowingSteamPlaySheet = false
    /// The Add D3DMetal sheet, opened from the Engines & Renderers page or from a game's Renderer pop-up.
    var isShowingD3DMetalSheet = false {
        didSet {
            if !isShowingD3DMetalSheet { rendererSelection.invalidate() }
        }
    }
    private(set) var rendererSelection = RendererSelection()
    private(set) var d3dMetalAdd = D3DMetalAdd.idle
    private(set) var rendererReview: RendererReview?
    /// The Wine version a game's page asked for and that game has not moved to yet. Forgotten when the app quits;
    /// the engine itself stays, in the list of engines.
    private(set) var wantedEngines: [String: EngineSpec] = [:]

    /// Decided once, before any window opens: whether the app starts in its setup window.
    let needsSetupAtLaunch: Bool
    /// Whether the setup window's corner button quits the app: true on a first run, when there is no main
    /// window to go back to.
    private(set) var setupIsFirstRun: Bool

    private let paths = Paths.app
    struct DraftKey: Hashable {
        let account: URL?
        let id: String
    }
    var account: URL?
    var drafts: [DraftKey: GameEdits] = [:]
    var launches = LaunchRequests()
    var handoffFailures = Set<String>()
    var launchTimeouts = Set<String>()
    var pendingInstalls = Set<String>()
    var waitingForGames = false
    var showGameWaitNotice = false
    var waitCancelled = false
    var vulkanRequests = Set<String>()
    var fixtureActive: Bool { isShowingFixture }
    private var refreshRevision = RefreshRevision()
    private var libraryFingerprint: String?
    private var cancellation: Cancellation?
    /// Set while showing made-up data for screenshots, so nothing replaces it.
    private var isShowingFixture = false

    init() {
        let isTakingScreenshots = Snapshotter.outputFolder != nil
        needsSetupAtLaunch = !isTakingScreenshots && !Setup(paths: paths).isReadyForSteamPlay
        setupIsFirstRun = needsSetupAtLaunch
        if needsSetupAtLaunch {
            // The setup window is the first thing drawn. Pictures this Mac already has are read before that, so
            // they are there on its first frame: seven small files, a few hundredths of a second.
            setupArt = Self.setupArtOnThisMac(paths)
        }
        // The model lives as long as the app, and every window and the menu bar read from it,
        // so it keeps itself up to date rather than relying on one window being open.
        if !isTakingScreenshots {
            Task { await keepRefreshing() }
            // Read early, so the setup window has its pictures whenever it is opened from the menu. Nothing is
            // fetched for a window nobody has asked for.
            if !needsSetupAtLaunch { Task { await loadSetupArt(fetching: false) } }
        }
    }

    var isBusy: Bool {
        waitingForGames || !launches.isEmpty || activity != nil || (setupProgress != nil && setupProgress?.isPaused == false)
            || (engineProgress != nil && engineProgress?.isPaused == false)
    }

    /// The engine a game runs on, for writing its launch options.
    func engine(for appID: String) -> EngineSpec {
        gameEngines[appID]?.runsOn ?? engines.first(where: \.isDefault)?.spec ?? .forSetup
    }
    /// True once a second engine is installed, which is when a game can be given a Wine version of its own.
    var hasSeveralEngines: Bool { engines.count(where: \.isInstalled) > 1 }
    var problem: SteamPlayProblem? { status.flatMap(SteamPlayProblem.init) }

    /// The one moment the setup window is in.
    var setupPhase: SetupPhase {
        let phase = SetupPhase(states: setup, progress: setupProgress, failure: setupFailure, steamPlay: steamPlayAdd,
                               remaining: setupDownloadBytes)
        // An interrupted registration can outlive the window or even the process.
        if phase == .done, upkeep.contains(.gameProfiles) {
            return .registrationFailed("Finish setup to make game profiles available in Steam.")
        }
        return phase
    }

    /// The longest side of a setup cover as it is kept in memory: three times its height on screen.
    private nonisolated static let setupArtPixels = 480

    /// The seven pictures when all of them are on this Mac already, read on the calling thread.
    private nonisolated static func setupArtOnThisMac(_ paths: Paths) -> [CGImage]? {
        guard let files = SetupArt(paths: paths).localFiles() else { return nil }
        let images = files.compactMap { ArtworkCache.imageNow(at: $0, pixels: setupArtPixels) }
        return images.count == files.count ? images : nil
    }

    /// Reads the setup window's pictures, fetching from Steam's servers those this Mac does not have. Called when
    /// the window appears and when Set Up is pressed; does nothing once they are in, or while a try is running.
    func loadSetupArt(fetching: Bool = true) async {
        // One read at a time. A caller that arrives during another's read waits for it, then looks again: the
        // earlier one may have been told not to fetch.
        while let running = setupArtLoad { await running.value }
        guard setupArt == nil, !isShowingFixture else { return }
        let paths = paths
        let pixels = Self.setupArtPixels
        let load = Task {
            let images = await Task.detached(priority: .userInitiated) { () -> [CGImage]? in
                let art = SetupArt(paths: paths)
                guard let files = fetching ? art.files() : art.localFiles() else { return nil }
                let images = files.compactMap { ArtworkCache.imageNow(at: $0, pixels: pixels) }
                return images.count == files.count ? images : nil
            }.value
            // Cleared here, before anyone waiting is let through.
            setupArtLoad = nil
            if let images, setupArt == nil, !isShowingFixture { setupArt = images }
        }
        setupArtLoad = load
        await load.value
    }

    // MARK: Reading

    func refresh() async {
        _ = await refreshIfCurrent()
    }

    /// Callers that verify a change must know whether this scan was actually accepted.
    func refreshIfCurrent() async -> Bool {
        let generation = refreshRevision.advance()
        guard !isShowingFixture else { return false }
        let paths = paths
        let known = libraryFingerprint
        let installed = library.installed
        let needsEngineSize = engineSize == nil
        let knownSizes = engineSizes
        let snapshot = await Task.detached {
            let reader = LibraryReader(paths: paths)
            let fingerprint = reader.fingerprint()
            let library = fingerprint == known ? nil : reader.read()
            var usage: [String: LayerUsage] = [:]
            for game in library?.installed ?? installed {
                usage[game.appID] = LayerUsage.lastRun(appID: game.appID, is32Bit: game.is32Bit, paths: paths)
            }
            // Wine engines, and which game uses which.
            let games = (library?.installed ?? installed).map(\.appID)
            let store = EngineStore(paths: paths)
            let fallback = store.defaultEngine()
            let pins = SteamConfig(paths: paths).compatTools()
            let profileTool = ProfileSteamTool(store: GameProfileStore(paths: paths))
            var gameEngines: [String: GameEngine] = [:]
            var copies: [String: EnvironmentCopy.Info] = [:]
            if let fallback {
                for appID in games {
                    let pin = profileTool.underlyingTool(pins[appID], for: appID).flatMap(EngineSpec.named(tool:))
                    gameEngines[appID] = GameEngine(pin: pin, runsOn: pin.flatMap { store.isInstalled($0) ? $0 : nil } ?? fallback)
                    copies[appID] = EnvironmentCopy(paths: paths).info(appID: appID)
                }
            }
            // Fixed windows: where one is set, where one can be, and which games asked for a size they did not get.
            let window = FixedWindow(paths: paths)
            var fixedWindows: [String: FixedWindow.Size] = [:]
            var withEnvironment: Set<String> = []
            var running: Set<String> = []
            var refused: Set<String> = []
            // Only D3DMetal has Direct3D 12; with it on the Mac there is nothing to say.
            let d3dMetalIsAdded = D3DMetalLink(paths: paths, spec: store.main()).linkedVersion() != nil
            let neededDirect3D12 = d3dMetalIsAdded ? [] : Set(games.filter { GameLogSigns.neededDirect3D12(appID: $0, paths: paths) })
            for appID in games {
                if window.isRunning(appID: appID) { running.insert(appID) }
                guard window.hasEnvironment(appID: appID) else { continue }
                withEnvironment.insert(appID)
                fixedWindows[appID] = window.size(appID: appID)
                if GameLogSigns.refusedScreenSize(appID: appID, paths: paths) { refused.insert(appID) }
            }
            let assignments = fallback.map { WineImpact.gameIDs(paths: paths, games: games, pins: pins, fallback: $0) } ?? [:]
            var sizes = knownSizes
            let rows = EngineSpec.all.map { spec in
                let isInstalled = store.isInstalled(spec)
                if isInstalled, sizes[spec.id] == nil { sizes[spec.id] = store.sizeOnDisk(spec) }
                return EngineRow(spec: spec, isInstalled: isInstalled, isDefault: spec == fallback,
                                 games: assignments[spec] ?? [], size: isInstalled ? sizes[spec.id] : nil)
            }
            return (
                status: StatusReader(paths: paths).read(),
                fingerprint: fingerprint,
                library: library,
                engines: rows,
                engineSizes: sizes,
                gameEngines: gameEngines,
                account: SteamConfig(paths: paths).settingsFile,
                vulkan: Set((library?.installed ?? installed).compactMap { game -> String? in
                    guard GameProfileStore(paths: paths).hasProfile(game.appID),
                          ProfileRuntime.requestsVulkan(game.appID, options: game.launchOptions,
                                                        install: game.installFolder, paths: paths) else { return nil }
                    return game.appID
                }),
                profiles: ProfileSetup(store: GameProfileStore(paths: paths)).inspect(games),
                copies: copies,
                fixedWindows: fixedWindows,
                withEnvironment: withEnvironment,
                running: running,
                refused: refused,
                neededDirect3D12: neededDirect3D12,
                logLines: LogReader(paths: paths).recentLines(),
                setup: Setup(paths: paths).states(),
                setupBytes: Setup(paths: paths).remainingDownloadBytes(),
                upkeep: Upkeep(paths: paths).plan(),
                upkeepBytes: Upkeep(paths: paths).steamPlayDownloadBytes(),
                usage: usage,
                engineSize: needsEngineSize ? Engine(paths: paths, spec: store.main()).sizeOnDisk() : nil
            )
        }.value
        guard !isShowingFixture, refreshRevision.accepts(generation, cancelled: Task.isCancelled) else { return false }
        if account != snapshot.account { account = snapshot.account }
        if vulkanRequests != snapshot.vulkan { vulkanRequests = snapshot.vulkan }
        // Only assign what changed, so views that read the rest are left alone.
        if status != snapshot.status { status = snapshot.status }
        if let fresh = snapshot.library {
            libraryFingerprint = snapshot.fingerprint
            if library != fresh { library = fresh }
        }
        if logLines != snapshot.logLines { logLines = snapshot.logLines }
        let states = Dictionary(uniqueKeysWithValues: snapshot.setup.map { ($0.step, $0.state) })
        if setup != states { setup = states }
        if setupDownloadBytes != snapshot.setupBytes { setupDownloadBytes = snapshot.setupBytes }
        if upkeep != snapshot.upkeep { upkeep = snapshot.upkeep }
        if upkeepDownloadBytes != snapshot.upkeepBytes { upkeepDownloadBytes = snapshot.upkeepBytes }
        if layerUsage != snapshot.usage { layerUsage = snapshot.usage }
        if let size = snapshot.engineSize { engineSize = size }
        if engines != snapshot.engines { engines = snapshot.engines }
        engineSizes = snapshot.engineSizes
        if gameEngines != snapshot.gameEngines { gameEngines = snapshot.gameEngines }
        if profileReadiness != snapshot.profiles { profileReadiness = snapshot.profiles }
        if environmentCopies != snapshot.copies { environmentCopies = snapshot.copies }
        if fixedWindows != snapshot.fixedWindows { fixedWindows = snapshot.fixedWindows }
        if gamesWithEnvironment != snapshot.withEnvironment { gamesWithEnvironment = snapshot.withEnvironment }
        if runningGames != snapshot.running { runningGames = snapshot.running }
        if refusedScreenSize != snapshot.refused { refusedScreenSize = snapshot.refused }
        if neededDirect3D12 != snapshot.neededDirect3D12 { neededDirect3D12 = snapshot.neededDirect3D12 }
        launchTimeouts.subtract(snapshot.running)
        handoffFailures.subtract(snapshot.running)
        pendingInstalls.subtract(self.library.installed.map(\.appID))
        reconcileSelection()
        return true
    }

    private func keepRefreshing() async {
        while !Task.isCancelled {
            if !isBusy { await refresh() }
            try? await Task.sleep(for: .seconds(10))
        }
    }

    /// A refresh must not switch tabs or lose the player’s selection.
    private func reconcileSelection() {
        guard selection?.showsHome != false else { return }
        if case .game(let id) = selection, library.game(id) != nil { return }
        let destination = library.featuredGame.map { SidebarSelection.game($0.appID) } ?? .home
        if selection != destination { selection = destination }
    }

    /// Replaces everything shown with prepared data. Used only to take screenshots of states this Mac is not in.
    func show(_ fixture: Fixture) {
        isShowingFixture = true
        drafts.removeAll()
        launchTimeouts.removeAll()
        handoffFailures.removeAll()
        launches = LaunchRequests()
        search = ""
        vulkanRequests = ["1174180"]
        reportGameID = nil
        gamePanel = nil
        showRegistrationReview = false
        status = fixture.status
        library = fixture.library
        setupArt = fixture.isWaitingForSetupArt ? nil : Self.setupArtOnThisMac(.live)
        logLines = fixture.logLines
        setup = fixture.setup
        setupDownloadBytes = [:]
        setupProgress = fixture.setupProgress
        setupFailure = fixture.setupFailure
        steamPlayAdd = fixture.steamPlayAdd
        setupIsFirstRun = fixture.isFirstRun
        lastGameID = nil
        selection = fixture.selection
        isShowingSteamPlaySheet = fixture.isShowingSteamPlaySheet
        isShowingD3DMetalSheet = fixture.d3dMetalAdd != nil
        d3dMetalAdd = fixture.d3dMetalAdd ?? .idle
        rendererReview = fixture.rendererReview
        wantedEngines = fixture.wantedEngines
        upkeep = fixture.upkeep
        upkeepProgress = fixture.upkeepProgress
        if case .working = upkeepProgress {
            activity = "Updating Steam Play"
        } else {
            activity = fixture.preview == .saving ? "Saving changes" : nil
        }
        upkeepTransfer = UpkeepTransfer()
        if let download = fixture.upkeepDownload {
            let attempt = upkeepTransfer.begin()
            let engine = EngineSpec.all.first { $0.pin.name == download.name }
            let pins = [Pins.notProton] + (engine.map { [$0.pin] } ?? [])
            upkeepTransfer.record(.file(download, UpkeepDownloads(pins: pins)), for: attempt)
        }
        upkeepDownloadBytes = fixture.upkeepDownloadBytes
        layerUsage = fixture.layerUsage
        engineSize = 1_300_000_000
        engines = fixture.engines
        engineProgress = fixture.engineProgress
        gameEngines = fixture.gameEngines
        profileReadiness = fixture.profileReadiness
        profileSetupID = fixture.profileSetupID
        profileStage = fixture.profileStage
        profileDownload = fixture.profileDownload
        profileIssues = fixture.profileIssues
        environmentCopies = fixture.environmentCopies
        recentlyMoved = fixture.recentlyMoved
        fixedWindows = fixture.fixedWindows
        gamesWithEnvironment = fixture.gamesWithEnvironment
        runningGames = fixture.runningGames
        refusedScreenSize = fixture.refusedScreenSize
        neededDirect3D12 = fixture.neededDirect3D12
        isReviewingReport = fixture.preview == .report
        waitingForGames = fixture.preview == .waiting
        showGameWaitNotice = waitingForGames && !isShowingD3DMetalSheet
        previewImpact = fixture.wineReview
        previewExpanded = fixture.expandedReview
        if case let .game(id) = selection, let chosen = library.game(id) {
            switch fixture.preview {
            case .draft: update(chosen) { $0.settings.frameCap = 30 }
            case .starting: _ = launches.begin(id)
            case .failed: launchTimeouts.insert(id)
            case .noSteamResponse: handoffFailures.insert(id)
            case .search: selection = .library; search = "Silent"
            case .noResults: selection = .library; search = "Silentt"
            default: break
            }
        }
    }

    /// Goes back to what is really on this Mac.
    func showLiveData() async {
        isShowingFixture = false
        activity = nil
        drafts = [:]
        launches = LaunchRequests()
        isReviewingReport = false
        showGameWaitNotice = false
        waitingForGames = false
        previewImpact = nil
        previewExpanded = false
        search = ""
        setupArt = Self.setupArtOnThisMac(paths)
        libraryFingerprint = nil
        setupProgress = nil
        setupFailure = nil
        steamPlayAdd = .idle
        setupIsFirstRun = needsSetupAtLaunch
        isShowingSteamPlaySheet = false
        isShowingD3DMetalSheet = false
        d3dMetalAdd = .idle
        wantedEngines = [:]
        lastGameID = nil
        selection = nil
        upkeepProgress = nil
        engineSize = nil
        profileReadiness = [:]
        profileSetupID = nil
        profileStage = nil
        profileIssues = [:]
        profileDownload = nil
        engineProgress = nil
        recentlyMoved = []
        await refresh()
    }

    // MARK: Changing things

    func fail(_ error: any Error, title: String) {
        errorTitle = title
        errorMessage = String(describing: error)
        let setupIsInFront = NSApp.keyWindow?.identifier?.rawValue.hasPrefix(WindowID.setup) ?? false
        if setupIsInFront {
            isShowingErrorInSetup = true
        } else {
            isShowingErrorInMain = true
        }
    }

    /// `failure` is the alert's title if the work throws: what Tannin could not do.
    private func perform(_ label: String, failure: String, _ work: @escaping @Sendable () throws -> Void) async {
        guard !isBusy else { return }
        activity = label
        do {
            try await Task.detached(operation: work).value
        } catch {
            fail(error, title: failure)
        }
        activity = nil
        await refresh()
    }

    func setUpdateFreeze(_ on: Bool) async {
        let paths = paths
        await perform(on ? "Pausing Steam updates" : "Resuming Steam updates",
                      failure: "Tannin couldn’t change Steam’s update settings") {
            let preference = UpdateFreeze(paths: paths)
            try preference.set(on)
            guard preference.isOn == on else { throw CocoaError(.fileWriteUnknown) }
        }
    }

    func hasProfile(_ id: String) -> Bool { GameProfileStore(paths: paths).hasProfile(id) }
    func profileFailure(_ id: String) -> String? { !isShowingFixture && profileReadiness[id] == .ready ? GameProfileStore(paths: paths).failureMessage(for: id) : nil }
    func profileEnabled(_ id: String) -> Bool { GameProfileStore(paths: paths).isEnabled(id) }
    func profileSubtitle(_ id: String) -> String? {
        if profileSetupID == id {
            switch profileStage {
            case .installing:
                guard let progress = profileDownload else { return "Installing Wine" }
                return progress.isVerifying ? "Verifying download" : "Downloading Wine"
            case .waitingForGame: return "Waiting for game to quit"
            case .applying: return "Applying game profile"
            case .updating: return "Updating profile"
            case .openingSteam: return "Opening Steam"
            default: return profileReadiness[id] == .update ? "Updating profile" : "Setting up"
            }
        }
        guard profileReadiness[id]?.needsSetup == true else { return nil }
        if profileReadiness[id] == .update {
            return profileIssues[id] == nil ? "Update available" : "Update paused"
        }
        return profileIssues[id] == nil ? "Needs setup" : "Setup paused"
    }

    func reviewProfile(for game: LibraryGame) {
        gamePanel = edits(game).changed ? .settings(game.appID) : .profile(game.appID)
    }

    func setUpProfile(_ id: String, reviewedBackup: EnvironmentCopy.Info? = nil) async {
        guard !isBusy, !isShowingFixture, library.installed.contains(where: { $0.appID == id }) else { return }
        let approvedAccount = account
        let restartApproved = status?.steamRunning == true
        guard await waitForGames(), !isBusy, approvedAccount == account else { return }
        let paths = paths
        profileSetupID = id
        let updating = profileReadiness[id] == .update
        activity = updating ? "Updating game profile" : "Setting up the game profile"
        profileIssues[id] = nil
        let token = Cancellation()
        cancellation = token
        let context = WorkContext(quiet: true, progress: { [weak self] progress in
            Task { @MainActor in
                guard self?.profileSetupID == id else { return }
                self?.profileDownload = progress
            }
        }, cancellation: token)
        do {
            let report: @Sendable (ProfileSetupStage) -> Void = { [weak self] stage in
                Task { @MainActor in
                    guard self?.profileSetupID == id else { return }
                    self?.profileStage = stage
                }
            }
            try await Task.detached {
                try ProfileSetup(store: GameProfileStore(paths: paths)).run(
                    id, context: context, approvedAccount: approvedAccount,
                    reviewedBackup: reviewedBackup, restartApproved: restartApproved, stage: report)
            }.value
        } catch {
            if error is DownloadError || (error is Cancelled && profileDownload != nil) {
                profileIssues[id] = .download
            } else {
                profileIssues[id] = .setup
                if !(error is Cancelled) { fail(error, title: updating ? "Profile update didn’t finish" : "Game setup didn’t finish") }
            }
        }
        await refresh()
        cancellation = nil
        profileSetupID = nil
        profileDownload = nil
        profileStage = nil
        activity = nil
    }

    func addSteamPlay() async {
        guard !fixtureActive else { return }
        selection = .steamPlay
        await addSteamPlayFromSetup()
    }

    /// On retry, never modify Steam again just to register the catalog or open the client.
    func addSteamPlayFromSetup() async {
        guard !fixtureActive else { return }
        guard !isBusy else { return }
        let resume: SteamPlayAdd
        if case let .registrationFailed(message) = setupPhase {
            resume = .registrationFailed(message)
        } else {
            resume = status?.steamPlay == .on ? steamPlayAdd : .idle
        }
        if resume != .reopenFailed {
            guard await waitForGames() else { return }
        }
        let paths = paths
        activity = resume == .reopenFailed ? "Opening Steam" : "Finishing setup"
        steamPlayAdd = .adding
        let result = await Task.detached {
            let addon = SteamAddon(paths: paths)
            let steam = SteamInstall(paths: paths)
            return resume.finish {
                try addon.enable()
            } register: {
                guard addon.state() == .on else { throw SteamAddonError.kitMissing }
                if steam.isRunning() { try addon.stopSteam() }
                try GameActivity.current(paths: paths).requireIdle()
                let store = GameProfileStore(paths: paths)
                try ProfileSteamTool.installCatalog(store: store)
                guard !ProfileSteamTool.catalogNeedsInstall(store: store) else {
                    throw ProfileError("Tannin couldn’t verify the game profiles. Try again.")
                }
            } open: {
                guard !steam.isRunning() else { return }
                try SteamLauncher(paths: paths).openSteam()
                // A successful request to Launch Services isn't proof of a running client.
                for _ in 0..<25 {
                    if steam.isRunning() { return }
                    Thread.sleep(forTimeInterval: 0.2)
                }
                throw GameSaveError.reopen
            }
        }.value
        await refresh()
        steamPlayAdd = result
        activity = nil
    }

    func removeSteamPlay() async {
        guard !fixtureActive else { return }
        guard !isBusy, await waitForGames() else { return }
        let paths = paths
        await perform("Removing Steam Play", failure: "Steam Play removal didn’t finish") {
            let addon = SteamAddon(paths: paths)
            try addon.disable(quiet: true)
            guard addon.state() == .off, SteamInstall(paths: paths).signature().isValve,
                  !UpdateFreeze(paths: paths).isOn else {
                throw ProfileError("Check Steam’s signature and update settings. Tannin couldn’t verify the restored app.")
            }
        }
        if status?.steamPlay == .off { steamPlayAdd = .idle }
    }

    // MARK: D3DMetal

    var d3dMetalIsAdded: Bool { status?.d3dMetalVersion != nil }

    var rendererInventory: RendererInventory {
        RendererInventory(games: library.installed,
                          engines: engines.filter(\.isInstalled).map(\.spec),
                          version: status?.d3dMetalVersion, profiles: profileReadiness,
                          usage: layerUsage, requestsVulkan: requestsVulkan)
    }

    // The Wine archive can be unpacked while its runner is still being built.
    // EngineRow uses EngineStore.isInstalled, which requires both.
    var hasRendererEngine: Bool { engines.contains(where: \.isInstalled) }

    var canChooseD3DMetal: Bool {
        RendererSelection.available(hasWine: hasRendererEngine, busy: isBusy)
    }

    @discardableResult
    func showD3DMetalSheet() -> Bool {
        guard canChooseD3DMetal, !isShowingD3DMetalSheet, !isShowingFixture else { return false }
        rendererSelection.invalidate()
        rendererReview = nil
        d3dMetalAdd = .idle
        isShowingD3DMetalSheet = true
        return true
    }

    /// Reserve the check synchronously so drops only report success if work actually starts.
    func checkD3DMetal(from url: URL, ticket: UUID) -> Bool {
        let installed = hasRendererEngine
        let busy = isBusy
        guard !isShowingFixture, isShowingD3DMetalSheet,
              rendererSelection.claim(ticket, hasWine: installed, busy: busy) else { return false }
        let request = rendererSelection.ticket
        let paths = paths
        rendererReview = nil
        activity = "Checking D3DMetal"
        d3dMetalAdd = .checking(url.lastPathComponent)
        Task {
            defer { activity = nil }
            do {
                let review = try await Task.detached { try EngineStore(paths: paths).checkD3DMetal(from: url) }.value
                guard rendererSelection.ticket == request, isShowingD3DMetalSheet else { return }
                rendererReview = review
                d3dMetalAdd = .idle
            } catch {
                guard rendererSelection.ticket == request, isShowingD3DMetalSheet else { return }
                d3dMetalAdd = .failed(String(describing: error))
                await refresh()
            }
        }
        return true
    }

    func installD3DMetal(_ review: RendererReview) async {
        guard canChooseD3DMetal, !isShowingFixture, rendererReview == review, isShowingD3DMetalSheet else { return }
        rendererSelection.invalidate()
        let request = rendererSelection.ticket
        guard await waitForGames(), rendererReview == review, isShowingD3DMetalSheet,
              rendererSelection.accepts(request, hasWine: hasRendererEngine, busy: isBusy) else { return }
        let paths = paths
        activity = "Adding D3DMetal"
        d3dMetalAdd = .checking(review.source.lastPathComponent)
        do {
            try await Task.detached {
                _ = try EngineStore(paths: paths).addD3DMetal(from: review.source, review: review)
            }.value
            rendererReview = nil
            activity = nil
            // What is on the Mac is read again first, so a page that was waiting for D3DMetal sees it arrive.
            await refresh()
            d3dMetalAdd = .idle
            isShowingD3DMetalSheet = false
        } catch {
            rendererReview = nil
            activity = nil
            d3dMetalAdd = .failed(String(describing: error))
            await refresh()
        }
    }

    /// Takes D3DMetal out again. No game's own choice is rewritten, so Steam stays open.
    func removeD3DMetal(_ review: RendererInventory.Removal) async {
        guard !isBusy, !isShowingFixture, await waitForGames(), !isBusy else { return }
        activity = "Checking affected games"
        let current = await refreshIfCurrent()
        activity = nil
        do {
            try review.validate(against: current ? rendererInventory.removal : nil)
        } catch {
            fail(error, title: "Review D3DMetal removal again")
            return
        }
        let paths = paths
        await perform("Removing D3DMetal", failure: "Tannin couldn’t remove D3DMetal") {
            try EngineStore(paths: paths).removeD3DMetal(review: review)
        }
    }

    // MARK: KosmicKrisp

    var kosmicKrispIsAdded: Bool { status.map { $0.kosmicKrisp != .notAdded } ?? false }

    /// Downloads KosmicKrisp, or replaces an earlier version. Steam stays open.
    func addKosmicKrisp() async {
        guard hasRendererEngine, !isBusy, !isShowingFixture, await waitForGames() else { return }
        let paths = paths
        await perform("Installing KosmicKrisp", failure: "Tannin couldn’t install KosmicKrisp") {
            try KosmicKrisp(paths: paths).install(WorkContext(quiet: true))
        }
    }

    func removeKosmicKrisp() async {
        guard !isBusy, !isShowingFixture, await waitForGames() else { return }
        let paths = paths
        await perform("Removing KosmicKrisp", failure: "Tannin couldn’t remove KosmicKrisp") {
            try KosmicKrisp(paths: paths).remove()
        }
    }

    func showD3DMetalInFinder() {
        guard let toolkit = EngineStore(paths: paths).d3dMetal() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([toolkit.lib.deletingLastPathComponent()])
    }

    /// Verify the affected item against a fresh plan. Other pending items remain actionable.
    func runUpkeep(_ item: Upkeep.Item) async {
        guard !fixtureActive else { return }
        guard !isBusy, upkeep.first == item, await waitForGames(),
              !isBusy, upkeep.first == item else { return }
        let paths = paths
        activity = "Updating Steam Play"
        upkeepProgress = .working(item)
        let attempt = upkeepTransfer.begin()
        let transfer: @Sendable (UpkeepTransfer.Event) -> Void = { [weak self] event in
            Task { @MainActor in
                guard let self, self.upkeepProgress == .working(item) else { return }
                self.upkeepTransfer.record(event, for: attempt)
            }
        }
        var failure: UpkeepProgress?
        do {
            try await Task.detached { try Upkeep(paths: paths).run(item, transfer: transfer) }.value
        } catch SteamAddonError.notPermitted {
            failure = .permissionDenied(item)
        } catch {
            failure = .failed(item, String(describing: error))
        }
        let refreshed = await refreshIfCurrent()
        if let failure {
            upkeepProgress = failure
        } else if !refreshed || status?.verifies(item, remaining: upkeep) != true {
            upkeepProgress = .failed(item, "Tannin couldn’t verify the update. Check Steam Play and try again.")
        } else {
            upkeepProgress = .completed(item)
            if item == .gameProfiles, case .registrationFailed = steamPlayAdd {
                steamPlayAdd = status?.steamRunning == true ? .idle : .reopenFailed
            }
        }
        upkeepTransfer = UpkeepTransfer()
        activity = nil
    }

    func dismissUpkeepResult() {
        if !isBusy { upkeepProgress = nil }
    }

    func checkUpkeep() async {
        guard !isBusy, let original = upkeepProgress else { return }
        let item: Upkeep.Item
        switch original {
        case .failed(let failed, _), .permissionDenied(let failed): item = failed
        default: return
        }
        activity = "Checking Steam Play"
        defer { activity = nil }
        guard await refreshIfCurrent(), upkeepProgress == original,
              problem == nil, status?.verifies(item, remaining: upkeep) == true else { return }
        upkeepProgress = nil
    }

    var hasUpkeepToShow: Bool { !upkeep.isEmpty || upkeepProgress != nil }

    // MARK: Wine engines

    /// Does something that rewrites Steam's settings: Steam is quit first if it is open, and reopened afterwards.
    private func withSteamClosed(_ label: String, failure: String, _ work: @escaping @Sendable () throws -> Void) async {
        let approvedAccount = account
        let approvedRestart = status?.steamRunning == true
        guard !isBusy, await waitForGames(), !isBusy else { return }
        let paths = paths
        await perform(label, failure: failure) {
            let config = SteamConfig(paths: paths)
            guard config.settingsFile == approvedAccount else { throw GameSaveError.accountChanged }
            let wasRunning = SteamInstall(paths: paths).isRunning()
            guard !wasRunning || approvedRestart else { throw GameSaveError.needsRestart }
            if wasRunning { try SteamAddon(paths: paths).stopSteam() }
            defer { if wasRunning { try? SteamLauncher(paths: paths).openSteam() } }
            try GameActivity.current(paths: paths).requireIdle()
            guard config.settingsFile == approvedAccount else { throw GameSaveError.accountChanged }
            try work()
        }
    }

    /// Downloads and installs another Wine engine beside the present one. Can be paused and resumed.
    func installEngine(_ spec: EngineSpec) async {
        guard !isBusy, !isShowingFixture else { return }
        if engines.contains(where: { $0.spec == spec && $0.isInstalled }) {
            guard await waitForGames() else { return }
        }
        let cancellation = Cancellation()
        self.cancellation = cancellation
        let retained = engineProgress?.spec == spec ? engineProgress?.download : nil
        engineProgress = EngineProgress(spec: spec, download: retained)
        let paths = paths
        let context = WorkContext(quiet: true, progress: { [weak self] progress in
            Task { @MainActor in
                guard self?.cancellation === cancellation, self?.engineProgress?.spec == spec,
                      self?.engineProgress?.isPaused == false else { return }
                self?.engineProgress?.download = progress
            }
        }, cancellation: cancellation)
        do {
            try await Task.detached { try EngineStore(paths: paths).install(spec, context) }.value
            engineProgress = nil
        } catch is Cancelled {
            engineProgress?.isPaused = true
        } catch {
            engineProgress = nil
            fail(error, title: "Tannin couldn’t install \(spec.title)")
        }
        self.cancellation = nil
        await refresh()
    }

    /// Fetches a Wine version a game's page asked for. Steam stays open; the game only moves when the user says
    /// so afterwards, from the notice on its page.
    func fetchEngine(_ spec: EngineSpec, for appID: String) async {
        wantedEngines[appID] = spec
        await installEngine(spec)
    }

    /// Leaves a game where it is after all. The engine that was fetched for it stays installed.
    func forgetWantedEngine(for appID: String) {
        wantedEngines[appID] = nil
    }

    func reviewWineChange(_ spec: EngineSpec, operation: WineImpact.Operation) async -> WineImpact? {
        guard !isBusy, !isShowingFixture else { return nil }
        let paths = paths
        let games = library.installed.map(\.appID)
        do {
            return try await Task.detached {
                try WineImpact(paths: paths, operation: operation, version: spec, games: games)
            }.value
        } catch {
            fail(error, title: "Tannin couldn’t check which games use \(spec.title)")
            return nil
        }
    }

    func applyWineChange(_ impact: WineImpact) async {
        guard !isBusy, !isShowingFixture else { return }
        let paths = paths
        let label = impact.operation == .remove ? "Removing \(impact.version.title)" : "Changing the default Wine version"
        let failure = "Tannin couldn’t change Wine versions"
        let apply: @Sendable () throws -> Void = {
            let ids = LibraryReader(paths: paths).read().installed.map(\.appID)
            try impact.apply(paths: paths, games: ids)
        }
        if impact.needsSteamClosed {
            await withSteamClosed(label, failure: failure, apply)
        } else {
            guard await waitForGames() else { return }
            await perform(label, failure: failure, apply)
        }
        if impact.operation == .makeDefault, engines.first(where: { $0.spec == impact.version })?.isDefault == true {
            recentlyMoved.formUnion(impact.moving.map(\.id))
        }
    }

    /// Puts back the copy of a game's Windows environment made before it last moved.
    func restoreGame(_ appID: String, reviewedBackup: EnvironmentCopy.Info?) async {
        let paths = paths
        await withSteamClosed("Restoring the Windows environment", failure: "Tannin couldn’t restore the backup") {
            guard let reviewedBackup, EnvironmentCopy(paths: paths).info(appID: appID) == reviewedBackup
            else { throw EngineStoreError.reviewChanged }
            try GameMove(paths: paths).restore(appID: appID)
        }
        recentlyMoved.remove(appID)
    }

    func showEngineInFinder(_ spec: EngineSpec) {
        NSWorkspace.shared.activateFileViewerSelecting([Engine(paths: paths, spec: spec).root])
    }

    // MARK: Asking Steam

    private func ask(_ request: SteamLauncher.Request) {
        guard !fixtureActive, !isBusy else { return }
        let paths = paths
        Task {
            do {
                try await Task.detached { try SteamLauncher(paths: paths).send(request) }.value
            } catch {
                fail(error, title: "Steam didn’t respond")
            }
        }
    }

    func openSteamLibrary() { ask(.library) }
    func showDownloads() { ask(.downloads) }

    func showInSteam(_ game: LibraryGame) { ask(.showInLibrary(game.appID)) }

    func openSteam() {
        guard !fixtureActive, SteamMenuCommand.openSteam.enabled(busy: isBusy) else { return }
        let paths = paths
        Task {
            do {
                try await Task.detached { try SteamLauncher(paths: paths).openSteam() }.value
                handoffFailures.removeAll()
                await refresh()
            } catch { fail(error, title: "Steam couldn’t open") }
        }
    }

    var previewImpact: WineImpact?
    var previewExpanded = false
    var isReviewingReport = false

    var logFile: URL { LogReader(paths: paths).addonLog }

    // MARK: Setup

    /// Does everything Tannin can do without asking: Rosetta if it is missing, the engine, then the bridge.
    /// Stops at the first step that fails or is paused; calling it again carries on from there, which is what
    /// Set Up, Resume and Try Again all do.
    func runSetup() async {
        guard !fixtureActive else { return }
        guard !isBusy else { return }
        // Where a paused or stopped run had got to: the bar stays there, and does not start again from nothing,
        // until the first report of the new run arrives.
        let earlier = setupProgress ?? setupFailure?.progress
        setupFailure = nil
        // The pictures may have been out of reach when the window opened; setup needs the network anyway.
        if setupArt == nil { Task { await loadSetupArt() } }
        for step in [Setup.Step.rosetta, .engine, .bridge] {
            if setup[step]?.isDone == true { continue }
            guard await run(step, after: earlier) else { return }
        }
    }

    /// Returns whether the step finished.
    private func run(_ step: Setup.Step, after earlier: SetupProgress?) async -> Bool {
        guard !isBusy else { return false }
        let cancellation = Cancellation()
        self.cancellation = cancellation
        setupProgress = SetupProgress(step: step, download: earlier?.step == step ? earlier?.download : nil)
        let paths = paths
        let context = WorkContext(quiet: true, progress: { [weak self] progress in
            Task { @MainActor in
                guard self?.cancellation === cancellation else { return }
                self?.report(progress, for: step)
            }
        }, cancellation: cancellation)

        var finished = false
        do {
            try await Task.detached {
                let setup = Setup(paths: paths)
                switch step {
                case .rosetta: try setup.installRosetta(context)
                case .engine: try setup.installEngine(context)
                case .bridge: try setup.installBridge(context)
                case .steam, .steamPlay: break
                }
            }.value
            finished = true
        } catch is Cancelled {
            setupProgress?.isPaused = true
        } catch {
            setupFailure = SetupFailure(error, during: setupProgress ?? SetupProgress(step: step))
            setupProgress = nil
        }
        self.cancellation = nil
        await refresh()
        // A finished step keeps saying where it got to until the disk has been read again. Clearing it first
        // would show the window what was on disk before the step: no progress, and the Set Up button again.
        if finished { setupProgress = nil }
        return finished
    }

    private func report(_ progress: DownloadProgress, for step: Setup.Step) {
        // Reports can arrive just after the step ended; those are dropped.
        guard setupProgress?.step == step, setupProgress?.isPaused == false else { return }
        setupProgress?.download = progress
    }

    func pauseDownloads() {
        cancellation?.cancel()
    }

    var setupDestination: SetupDestination {
        let selected: String? = if case let .game(id) = selection { id } else { nil }
        return SetupDestination(library: library, selected: selected, scanned: libraryFingerprint != nil || isShowingFixture)
    }

    func showMyGames() {
        search = ""
        switch setupDestination {
        case .scanning, .empty: return
        case .installed(let id), .installing(let id):
            selection = .game(id)
        case .notInstalled(let id):
            selection = .game(id)
        }
    }
}
