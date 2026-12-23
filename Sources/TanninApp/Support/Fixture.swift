import Foundation
import TanninCore

/// Prepared data for one screen state, used only to take screenshots of states this Mac is not in.
/// Showing a fixture changes nothing outside the app.
struct Fixture {
    var status: TanninStatus
    var library: Library
    var logLines: [LogLine] = []
    var setup: [Setup.Step: Setup.State] = Fixture.setupDone
    var setupProgress: SetupProgress?
    var setupFailure: SetupFailure?
    var steamPlayAdd = SteamPlayAdd.idle
    /// Whether the setup window is drawn as on a first run, when its corner button quits the app.
    var isFirstRun = true
    /// Whether the setup window's Details are open.
    var showsSetupDetails = false
    /// True to show the setup window as it is before its seven pictures have arrived.
    var isWaitingForSetupArt = false
    var selection: SidebarSelection?
    var isShowingSteamPlaySheet = false
    /// What Tannin knows about its own updates; nil is a copy that cannot update itself.
    var updates: UpdateStatus?
    var profileReadiness: [String: ProfileReadiness] = [:]
    var profileSetupID: String?
    var profileStage: ProfileSetupStage?
    var profileDownload: DownloadProgress?
    var profileIssues: [String: AppModel.ProfileIssue] = [:]
    var upkeep: [Upkeep.Item] = []
    var upkeepProgress: UpkeepProgress?
    var upkeepDownload: DownloadProgress?
    var upkeepDownloadBytes: Int64 = 0
    var layerUsage: [String: LayerUsage] = [:]
    var engines: [EngineRow] = Fixture.oneEngine
    var engineProgress: EngineProgress?
    var gameEngines: [String: GameEngine] = [:]
    var environmentCopies: [String: EnvironmentCopy.Info] = [:]
    var recentlyMoved: Set<String> = []
    var fixedWindows: [String: FixedWindow.Size] = [:]
    /// The fixtures' games have all been started, unless a scenario says otherwise.
    var gamesWithEnvironment: Set<String> = ["1544360", "50300"]
    var runningGames: Set<String> = []
    var refusedScreenSize: Set<String> = []
    var neededDirect3D12: Set<String> = []
    /// The Wine version a game's page fetched and the game has not moved to yet.
    var wantedEngines: [String: EngineSpec] = [:]
    /// Set to show the Add D3DMetal sheet, in this state.
    var d3dMetalAdd: D3DMetalAdd?
    var rendererReview: RendererReview?

    enum Preview {
        case draft, saving, starting, failed, noSteamResponse, search, noResults, report, waiting
    }
    var preview: Preview?
    var wineReview: WineImpact?
    var expandedReview = false

    /// Every drawn state of the main window, by the name its picture is saved under.
    static var mainWindowScenarios: [(name: String, fixture: Fixture)] {
        [
            ("showcase-home", showcase()),
            ("showcase-library", showcase(.library)),
            ("showcase-settings", showcase()),
            ("showcase-custom", showcase(options: "NOTPROTON_ENV_TANNIN_LAYER=d3dmetal MTL_HUD_ENABLED=1 %command%")),
            ("showcase-profile", showcase(state: .update, options: "MTL_HUD_ENABLED=1 %command%")),
            ("showcase-missing", showcase(state: .install(.wine1123, bytes: 482_494_327))),
            ("showcase-steam", showcase(.steamPlay)),
            ("showcase-engines", showcase(.renderers)),
            ("showcase-logs", showcase(.logs)),
            ("showcase-activity", showcase(.activity, state: .update)),
            ("showcase-general", showcase(.general)),
            ("showcase-registration", showcase(.game("1174180"), register: true)),
            ("menu-ready", Fixture(status: ready, library: threeGames, selection: .game(lego.appID), runningGames: [silentHunter.appID])),
            ("menu-busy", Fixture(status: ready, library: threeGames, selection: .game(lego.appID),
                                  runningGames: [silentHunter.appID], preview: .waiting)),
            ("menu-downloading", Fixture(status: ready, library: threeGames, selection: .game(lego.appID),
                                        engineProgress: downloading, runningGames: [silentHunter.appID], preview: .failed)),
            ("menu-paused", Fixture(status: ready, library: threeGames, selection: .game(lego.appID),
                                   engineProgress: paused, runningGames: [silentHunter.appID], preview: .failed)),
            ("menu-starting", Fixture(status: ready, library: threeGames, selection: .game(lego.appID),
                                     runningGames: [silentHunter.appID], preview: .starting)),
            ("menu-saving", Fixture(status: ready, library: threeGames, selection: .game(lego.appID),
                                   runningGames: [silentHunter.appID], preview: .saving)),
            ("menu-attention", Fixture(status: ready, library: library, selection: .steamPlay, upkeep: [.graphicsLayers],
                                      upkeepProgress: .failed(.graphicsLayers, "Try again."))),
            ("game-edited", Fixture(status: ready, library: library, selection: .game(lego.appID), preview: .draft)),
            ("game-launching", Fixture(status: ready, library: library, selection: .game(lego.appID), preview: .starting)),
            ("game-failed", Fixture(status: ready, library: library, selection: .game(lego.appID), preview: .failed)),
            ("game-handoff", Fixture(status: ready, library: library, selection: .game(lego.appID), preview: .noSteamResponse)),
            ("game-waiting", Fixture(status: ready, library: threeGames, selection: .game(lego.appID),
                                     runningGames: [silentHunterInstalled.appID], preview: .waiting)),
            ("game-long-title", Fixture(status: ready, library: Library(installed: [longTitle], notInstalled: []),
                                        selection: .game(longTitle.appID), preview: .draft)),
            ("library-match", Fixture(status: ready, library: library, selection: .game(silentHunter.appID), preview: .search)),
            ("library-no-results", Fixture(status: ready, library: library, selection: .game(lego.appID), preview: .noResults)),
            ("game-installing", installingPreview),
            ("game", Fixture(status: ready, library: library, selection: .game(lego.appID), layerUsage: [lego.appID: .d3dMetal])),
            ("game-d3dmetal", chosen("NOTPROTON_ENV_TANNIN_LAYER=d3dmetal D3DM_ENABLE_METALFX=1 D3DM_MAX_FPS=60 %command%", ran: .d3dMetal)),
            ("game-dxmt", chosen("NOTPROTON_RUNNER_VARIANT=tannin-dxmt-1123 DXMT_CONFIG=d3d11.preferredMaxFrameRate=60 %command%", ran: .dxmt)),
            ("game-dxvk", chosen("NOTPROTON_RUNNER_VARIANT=tannin-plain-1123 NOTPROTON_TANNIN_DXVK_1123=1 DXVK_ASYNC=1 DXVK_FRAME_RATE=60 %command%", ran: nil)),
            ("profile-setup-missing", profileSetupFixture(.install(.wine1123, bytes: 482_494_327))),
            ("profile-setup-downloading", profileSetupFixture(.install(.wine1123, bytes: 482_494_327), stage: .installing)),
            ("profile-setup-waiting", profileSetupFixture(.use(.wine1123), stage: .waitingForGame)),
            ("profile-setup-switching", profileSetupFixture(.use(.wine1123), stage: .applying)),
            ("profile-update-available", profileSetupFixture(.update)),
            ("profile-setup-ready", profileSetupFixture(.ready)),
            ("profile-setup-off", profileSetupFixture(.off)),
            ("profile-setup-retry", profileSetupFixture(.install(.wine1123, bytes: 296_000_000), retry: true)),
            ("game-profile-rdr2", profileSetupFixture(.ready)),
            ("game-profile-default-wine", readyWithDefaultWine),
            ("game-profile-default", Fixture(status: ready, library: library, selection: .game(lego.appID))),
            ("game-never-run", Fixture(status: ready, library: library, selection: .game(lego.appID))),
            ("game-32-bit", thirtyTwoBit(ran: .dxmt)),
            ("game-direct3d-9", thirtyTwoBit(ran: .wineOwn)),
            ("game-no-toolkit", Fixture(status: noToolkit, library: Library(installed: [legoCapped], notInstalled: [silentHunter, specOps]),
                                        selection: .game(lego.appID), layerUsage: [lego.appID: .dxmt])),
            ("steam-play", Fixture(status: ready, library: library, selection: .steamPlay)),
            ("steam-play-off", Fixture(status: steamPlayOff, library: library, selection: .steamPlay)),
            ("steam-play-steam-moved", Fixture(status: steamUpdated, library: library, selection: .steamPlay)),
            ("steam-play-release-checking", Fixture(status: steamUpdated, library: library, selection: .steamPlay, updates: .checking)),
            ("steam-play-release-available", Fixture(status: steamUpdated, library: library, selection: .steamPlay, updates: newer)),
            ("steam-play-release-offline", Fixture(status: steamUpdated, library: library, selection: .steamPlay, updates: offline)),
            ("steam-play-release-current", Fixture(status: steamUpdated, library: library, selection: .steamPlay, updates: .upToDate)),
            ("steam-play-waiting", Fixture(status: status(addonLoaded: nil), library: library, selection: .steamPlay)),
            ("steam-play-other-tool", Fixture(status: status(steamPlay: .foreign("/usr/local/lib/other.dylib")), library: library, selection: .steamPlay)),
            ("steam-play-setup-unfinished", Fixture(status: nothingInstalled, library: .empty, selection: .steamPlay, engines: noEngine)),
            ("steam-play-one-left", Fixture(status: ready, library: library, selection: .steamPlay, upkeep: [.gameProfiles], upkeepProgress: .completed(.graphicsLayers))),
            ("profile-sidebar", Fixture(status: ready, library: library, selection: .game(lego.appID), upkeep: [.gameProfiles])),
            ("steam-play-mixed", Fixture(status: ready, library: library, selection: .steamPlay, upkeep: [.graphicsLayers, .gameProfiles])),
            ("steam-play-superseded", Fixture(status: ready, library: library, selection: .steamPlay,
                    upkeep: [.graphicsLayers, .gameProfiles], upkeepProgress: .failed(.gameProfiles, "Steam was still running."))),
            ("profile-registration", Fixture(status: ready, library: library, selection: .steamPlay, upkeep: [.gameProfiles])),
            ("profile-registration-working", Fixture(status: ready, library: library, selection: .steamPlay, upkeep: [.gameProfiles],
                                                     upkeepProgress: .working(.gameProfiles))),
            ("steam-play-after-update", Fixture(status: ready, library: library, selection: .steamPlay, upkeep: [.graphicsLayers])),
            ("steam-play-after-update-working", Fixture(status: ready, library: library, selection: .steamPlay, upkeep: [.graphicsLayers],
                                                        upkeepProgress: .working(.graphicsLayers))),
            ("steam-play-after-update-finished", Fixture(status: ready, library: library, selection: .steamPlay, upkeepProgress: .finished)),
            ("steam-play-after-update-failed", Fixture(status: ready, library: library, selection: .steamPlay, upkeep: [.graphicsLayers],
                                                       upkeepProgress: .failed(.graphicsLayers, "Quit the Windows game that’s running, then try again."))),
            ("after-update-sidebar", Fixture(status: ready, library: library, selection: .game(lego.appID), upkeep: [.graphicsLayers],
                                             layerUsage: [lego.appID: .d3dMetal])),
            ("steam-play-update", updating(nil)),
            ("steam-play-update-downloading", updating(.working(.steamPlay), download: DownloadProgress(
                name: Pins.engine1119.name, received: 212_000_000, total: Pins.engine1119.size, isVerifying: false))),
            ("steam-play-update-working", updating(.working(.steamPlay))),
            ("steam-play-update-finished", Fixture(status: ready(on: .wine1119), library: library, selection: .steamPlay, upkeepProgress: .finished,
                                                   engines: earlierEngines)),
            ("steam-play-update-failed", updating(.permissionDenied(.steamPlay))),
            ("update-sidebar", updating(nil, selection: .game(lego.appID))),
            ("renderers-update", updating(nil, selection: .renderers)),
            ("steam-play-newer-steam", Fixture(status: status(steamBuild: "1796257707"), library: library, selection: .steamPlay)),
            ("renderers-vulkan", vulkanInventory),
            ("wine-review-short", wineReview([lego])),
            ("wine-review-long", wineReview([lego, longTitle] + (1...12).map {
                LibraryGame(appID: String(92000 + $0), name: "Game \($0)", install: .installed)
            }, replaceBackup: true)),
            ("wine-review-expanded", wineReview([lego], staying: [longTitle, specOpsInstalled])),
            ("wine-review-blocked", wineReview([rdr2], blocked: true)),
            ("wine-review-empty", wineReview([])),
            ("renderers", Fixture(status: ready, library: threeGames, selection: .renderers, layerUsage: threeGamesUsage, engines: oneEngineThreeGames)),
            ("renderers-kosmickrisp", Fixture(status: status(kosmicKrisp: .added), library: threeGames, selection: .renderers,
                                              layerUsage: threeGamesUsage, engines: oneEngineThreeGames)),
            ("renderers-no-d3dmetal", Fixture(status: noToolkit, library: threeGames, selection: .renderers, layerUsage: threeGamesUsage,
                                              engines: oneEngineThreeGames)),
            ("renderers-downloading", Fixture(status: ready, library: library, selection: .renderers, engineProgress: downloading)),
            ("renderers-paused", Fixture(status: ready, library: library, selection: .renderers, engineProgress: paused)),
            ("renderers-two-engines", Fixture(status: ready, library: twoGames, selection: .renderers, engines: twoEngines)),
            ("renderers-setup-unfinished", Fixture(status: nothingInstalled, library: .empty, selection: .renderers, engines: noEngine)),
            ("d3dmetal-sheet", Fixture(status: noToolkit, library: library, selection: .renderers, d3dMetalAdd: .idle)),
            ("d3dmetal-sheet-checking", Fixture(status: noToolkit, library: library, selection: .renderers,
                                                d3dMetalAdd: .checking("Game_Porting_Toolkit_4.0_beta_3.dmg"))),
            ("d3dmetal-sheet-not-signed", Fixture(status: noToolkit, library: library, selection: .renderers,
                                                  d3dMetalAdd: .failed(GPTKError.notApple("").description))),
            ("d3dmetal-sheet-wrong-image", Fixture(status: noToolkit, library: library, selection: .renderers,
                                                   d3dMetalAdd: .failed(GPTKError.notAToolkit("").description))),
            ("d3dmetal-sheet-wait", Fixture(status: status(d3dMetal: "3.0"), library: library, selection: .renderers,
                engines: twoEngines, runningGames: [lego.appID], d3dMetalAdd: .idle, rendererReview: RendererReview(
                    source: URL(fileURLWithPath: "/Game_Porting_Toolkit_4.0_beta_3.dmg"), proposed: "4.0b3",
                    installed: "3.0", engines: [.wine1123, .wine1119]), preview: .waiting)),
            ("d3dmetal-sheet-replace", Fixture(status: status(d3dMetal: "3.0"), library: library, selection: .renderers,
                engines: twoEngines, d3dMetalAdd: .idle, rendererReview: RendererReview(
                    source: URL(fileURLWithPath: "/Game_Porting_Toolkit_4.0_beta_3.dmg"), proposed: "4.0b3",
                    installed: "3.0", engines: [.wine1123, .wine1119]))),
            ("game-wine", wineVersion(pin: nil)),
            ("game-wine-pinned", wineVersion(pin: .wine1119)),
            ("game-two-notices", {
                var fixture = wineVersion(pin: .wine1119, justMoved: true)
                fixture.refusedScreenSize = [lego.appID]
                return fixture
            }()),
            ("game-wine-moved", wineVersion(pin: .wine1119, justMoved: true)),
            ("game-no-notices", wineVersion(pin: .wine1119)),
            ("game-wine-removed", Fixture(status: ready, library: library, selection: .game(lego.appID), layerUsage: [lego.appID: .d3dMetal],
                                          gameEngines: [lego.appID: GameEngine(pin: .wine1119, runsOn: .wine1123)])),
            ("game-d3dmetal-removed", Fixture(status: noToolkit, library: Library(installed: [legoOnD3DMetal], notInstalled: [silentHunter, specOps]),
                                              selection: .game(lego.appID), layerUsage: [lego.appID: .dxmt])),
            ("game-needs-direct3d-12", Fixture(status: noToolkit, library: Library(installed: [legoCapped], notInstalled: [silentHunter, specOps]),
                                               selection: .game(lego.appID), neededDirect3D12: [lego.appID])),
            ("game-wine-fetching", Fixture(status: ready, library: library, selection: .game(lego.appID), layerUsage: [lego.appID: .d3dMetal],
                                           engineProgress: downloading, wantedEngines: [lego.appID: .wine1119])),
            ("game-wine-fetch-paused", Fixture(status: ready(on: .wine1119), library: library, selection: .game(lego.appID),
                engines: earlierEngines, engineProgress: EngineProgress(spec: .wine1123, download: DownloadProgress(
                    name: EngineSpec.wine1123.pin.name, received: 212_000_000, total: EngineSpec.wine1123.pin.size,
                    isVerifying: false), isPaused: true),
                gameEngines: [lego.appID: GameEngine(pin: nil, runsOn: .wine1119)], wantedEngines: [lego.appID: .wine1123])),
            ("game-wine-arrived", Fixture(status: ready, library: library, selection: .game(lego.appID), layerUsage: [lego.appID: .d3dMetal],
                                          engines: twoEngines, gameEngines: [lego.appID: GameEngine(pin: nil, runsOn: .wine1123)],
                                          wantedEngines: [lego.appID: .wine1119])),
            ("game-fixed-window", fixedWindow(size: .usual)),
            ("game-fixed-window-off", fixedWindow(size: nil)),
            ("game-fixed-window-notice", fixedWindow(size: nil, refused: true)),
            ("game-fixed-window-never-started", fixedWindow(size: nil, started: false)),
            ("game-fixed-window-running", fixedWindow(size: .usual, running: true)),
            ("logs-profile-update", profileReport(lines: 60)),
            ("logs-short", profileReport(lines: 3)),
            ("logs-empty", Fixture(status: ready, library: .empty, selection: .logs, preview: .report)),
            ("logs-review", Fixture(status: ready, library: library, logLines: log, selection: .logs, preview: .report)),
            ("logs", Fixture(status: ready, library: library, logLines: log, selection: .logs)),
            ("empty", Fixture(status: ready, library: .empty, selection: nil)),
            ("not-installed", Fixture(status: ready, library: library, selection: .game(silentHunter.appID))),
            ("not-installed-no-toolkit", Fixture(status: noToolkit, library: library, selection: .game(silentHunter.appID))),
            ("attention", Fixture(status: steamUpdated, library: library, selection: .game(lego.appID))),
            ("sheet", Fixture(status: steamPlayOff, library: library, selection: .steamPlay, isShowingSteamPlaySheet: true)),
            ("update", Fixture(status: ready, library: library, selection: .game(lego.appID), updates: newer)),
            ("steam-moved-update", steamMoved(newer)),
            ("steam-moved-none", steamMoved(.upToDate)),
            ("steam-moved-checking", steamMoved(.checking)),
            ("steam-moved-failed", steamMoved(offline)),
        ]
    }

    /// Every drawn state of the setup window, by the name its picture is saved under.
    static var setupScenarios: [(name: String, fixture: Fixture)] {
        func window(_ states: [Setup.Step: Setup.State], status: TanninStatus = steamPlayOff, library: Library = setupLibrary,
                    progress: SetupProgress? = nil, failure: SetupFailure? = nil, steamPlay: SteamPlayAdd = .idle,
                    isFirstRun: Bool = true, details: Bool = false, artWaiting: Bool = false) -> Fixture {
            Fixture(status: status, library: library, setup: states, setupProgress: progress, setupFailure: failure,
                    steamPlayAdd: steamPlay, isFirstRun: isFirstRun, showsSetupDetails: details, isWaitingForSetupArt: artWaiting)
        }
        func engine(_ received: Int64, verifying: Bool = false, paused: Bool = false) -> SetupProgress {
            SetupProgress(step: .engine, download: DownloadProgress(name: EngineSpec.forSetup.pin.name, received: received, total: EngineSpec.forSetup.pin.size, isVerifying: verifying),
                          isPaused: paused)
        }
        func bridge(_ pin: Pin, _ received: Int64, verifying: Bool = false) -> SetupProgress {
            SetupProgress(step: .bridge, download: DownloadProgress(name: pin.name, received: received, total: pin.size, isVerifying: verifying))
        }
        let stopped = SetupFailure(DownloadError.allSourcesFailed(name: EngineSpec.forSetup.pin.name, lastError: ""), during: engine(312_000_000))
        let damaged = SetupFailure(DownloadError.wrongHash(name: EngineSpec.forSetup.pin.name, expected: "", actual: ""), during: engine(EngineSpec.forSetup.pin.size ?? 0))
        let noRosetta = setupStates(rosetta: .ready)
        let engineHere = setupStates(engine: .done("Wine 11.23"), bridge: .ready)
        let lastStep = setupStates(engine: .done("Wine 11.23"), bridge: .done("NotProton 1.2.9"), steamPlay: .ready)
        let foreign = setupStates(engine: .done("Wine 11.23"), bridge: .done("NotProton 1.2.9"), steamPlay: .waiting("Another tool has modified Steam"))
        let oneGame = Library(installed: [], notInstalled: [game("15210", "Silent Hunter III", install: .notInstalled)])
        return [
            // The four moments, in the order someone meets them.
            ("setup-before", window(setupStates())),
            ("setup", window(setupStates(), progress: engine(312_000_000))),
            ("setup-last-step", window(lastStep)),
            ("setup-reopen", window(setupDone, status: ready, steamPlay: .reopenFailed)),
            ("setup-registration", window(setupDone, status: ready, steamPlay: .registrationFailed("Steam Play couldn’t register game profiles."))),
            ("setup-done-installed", window(setupDone, status: ready, library: library)),
            ("setup-done-installing", window(setupDone, status: ready, library: installingPreview.library)),
            ("setup-done", window(setupDone, status: noToolkit)),
            // The wait, phase by phase.
            ("setup-before-rosetta", window(noRosetta)),
            ("setup-rosetta", window(noRosetta, progress: SetupProgress(step: .rosetta))),
            ("setup-unpacking", window(setupStates(), progress: engine(EngineSpec.forSetup.pin.size ?? 0, verifying: true))),
            ("setup-bridge", window(engineHere, progress: bridge(Pins.valveLinux, 22_500_000))),
            ("setup-building", window(engineHere, progress: bridge(Pins.valveWin64, Pins.valveWin64.size ?? 0, verifying: true))),
            ("setup-paused", window(setupStates(), progress: engine(312_000_000, paused: true))),
            ("setup-failed", window(setupStates(), failure: stopped)),
            ("setup-failed-damaged", window(setupStates(), failure: damaged)),
            ("setup-continue", window(engineHere)),
            // The Steam Play step.
            ("setup-adding", window(lastStep, steamPlay: .adding)),
            ("setup-refused", window(lastStep, steamPlay: .refused)),
            ("setup-add-failed", window(lastStep, steamPlay: .failed(SteamAddonError.steamStillRunning.description))),
            ("setup-foreign", window(foreign, status: status(steamPlay: .foreign("/usr/local/lib/other.dylib"), addonLoaded: nil))),
            // Details.
            ("setup-details", window(setupStates(), progress: engine(312_000_000), details: true)),
            ("setup-details-last-step", window(lastStep, details: true)),
            ("setup-details-before", window(noRosetta, details: true)),
            // Before the seven pictures have arrived: each place holds its cover's colours.
            ("setup-art-waiting", window(setupStates(), artWaiting: true)),
            ("setup-art-waiting-working", window(setupStates(), progress: engine(312_000_000), artWaiting: true)),
            // Without Steam or without games, and opened again later.
            ("setup-no-steam", window(setupStates(steam: .ready), library: .empty)),
            ("setup-no-library", window(setupStates(), library: .empty)),
            ("setup-one-game", window(setupStates(), library: oneGame)),
            ("setup-done-no-games", window(setupDone, status: noToolkit, library: .empty)),
            ("setup-done-again", window(setupDone, status: ready, isFirstRun: false)),
        ]
    }

    /// The setup window part-way through the engine download.
    static var setupDownloading: Fixture { setupScenarios.first { $0.name == "setup" }!.fixture }

    /// The five steps on a Mac that has Rosetta and Steam and nothing of Tannin's, with any of them replaced.
    private static func setupStates(rosetta: Setup.State = .done("Installed"), steam: Setup.State = .done("In Applications"),
                                    engine: Setup.State = .ready, bridge: Setup.State = .waiting("Needs Wine first"),
                                    steamPlay: Setup.State = .waiting("Needs the steps above first")) -> [Setup.Step: Setup.State] {
        [.rosetta: rosetta, .steam: steam, .engine: engine, .bridge: bridge, .steamPlay: steamPlay]
    }

    /// A library of 103 Windows games, none installed. The covers across the setup window are not taken from it:
    /// they are the same seven for everyone, read here from Steam's own copies on this Mac.
    private static let setupLibrary = Library(
        installed: [],
        notInstalled: (1...103).map { LibraryGame(appID: "9\(100_000 + $0)", name: "Game \($0)", install: .notInstalled) })

    /// Every drawn state of the Updates group in Settings.
    static var settingsScenarios: [(name: String, updates: UpdateStatus?)] {
        [("plain", nil), ("up-to-date", .upToDate), ("checking", .checking), ("update", newer), ("failed", offline)]
    }

    // MARK: Pieces

    private static let setupDone: [Setup.Step: Setup.State] = [
        .rosetta: .done("Installed"), .steam: .done("In Applications"), .engine: .done("Wine 11.23"),
        .bridge: .done("NotProton 1.2.9"), .steamPlay: .done("On"),
    ]

    private static func status(steamPlay: SteamAddon.State = .on, addonLoaded: Bool? = true, d3dMetal: String? = "4.0b3",
                               engineInstalled: Bool = true, steamBuild: String = Pins.steamTriedBuild,
                               engine: EngineSpec = .forSetup, bridge: String = Pins.notProtonVersion,
                               kosmicKrisp: KosmicKrispState = .notAdded) -> TanninStatus {
        TanninStatus(
            steamInstalled: true, steamPlay: steamPlay, steamBuild: steamBuild, steamRunning: false,
            steamIsValveSigned: steamPlay == .off, addonLoaded: addonLoaded, updateFreeze: steamPlay != .off, engineInstalled: engineInstalled,
            engineWine: engine.wine, d3dMetalVersion: d3dMetal, bridgeVersion: bridge, runnerProblems: [],
            kosmicKrisp: kosmicKrisp
        )
    }

    /// A Mac set up by Tannin 0.7 that has just updated to this one: Wine 11.19 from the earlier release and
    /// the earlier Steam bridge, with "Update Steam Play" on offer.
    private static let setUpByAnEarlierTannin = status(engine: .wine1119, bridge: Pins.notProtonEarlierVersion)
    private static let earlierEngines: [EngineRow] = [
        EngineRow(spec: .wine1123, isInstalled: false, isDefault: false, games: [], size: nil),
        EngineRow(spec: .wine1119, isInstalled: true, isDefault: true, games: ["1544360"], size: 1_300_000_000),
        EngineRow(spec: .wine1117, isInstalled: false, isDefault: false, games: [], size: nil),
    ]
    private static let updateBytes = (Pins.notProton.size ?? 0) + (Pins.engine1119.size ?? 0)
    private static func updating(_ progress: UpkeepProgress?, download: DownloadProgress? = nil,
                                 selection: SidebarSelection = .steamPlay) -> Fixture {
        Fixture(status: setUpByAnEarlierTannin, library: library, selection: selection, upkeep: progress == .finished ? [] : [.steamPlay],
                upkeepProgress: progress, upkeepDownload: download, upkeepDownloadBytes: updateBytes,
                layerUsage: [lego.appID: .d3dMetal], engines: earlierEngines)
    }

    /// The engine list as it is before a second engine is installed.
    static let oneEngine: [EngineRow] = [
        EngineRow(spec: .wine1123, isInstalled: true, isDefault: true, games: ["1544360"], size: 1_300_000_000),
        EngineRow(spec: .wine1119, isInstalled: false, isDefault: false, games: [], size: nil),
        EngineRow(spec: .wine1117, isInstalled: false, isDefault: false, games: [], size: nil),
    ]

    /// The list on a Mac with three games, as the board draws it.
    private static let oneEngineThreeGames: [EngineRow] = [
        EngineRow(spec: .wine1123, isInstalled: true, isDefault: true, games: ["1544360", "15210", "50300"], size: 1_300_000_000),
        EngineRow(spec: .wine1119, isInstalled: false, isDefault: false, games: [], size: nil),
        EngineRow(spec: .wine1117, isInstalled: false, isDefault: false, games: [], size: nil),
    ]

    /// Before setup has installed anything.
    private static let noEngine: [EngineRow] = [
        EngineRow(spec: .wine1123, isInstalled: false, isDefault: false, games: [], size: nil),
        EngineRow(spec: .wine1119, isInstalled: false, isDefault: false, games: [], size: nil),
        EngineRow(spec: .wine1117, isInstalled: false, isDefault: false, games: [], size: nil),
    ]

    private static let downloading = EngineProgress(
        spec: .wine1119,
        download: DownloadProgress(name: Pins.engine1119.name, received: 212_000_000, total: Pins.engine1119.size, isVerifying: false))
    private static let paused = EngineProgress(
        spec: .wine1119,
        download: DownloadProgress(name: Pins.engine1119.name, received: 212_000_000, total: Pins.engine1119.size, isVerifying: false),
        isPaused: true)

    private static let twoEngines: [EngineRow] = [
        EngineRow(spec: .wine1123, isInstalled: true, isDefault: true, games: ["1544360"], size: 1_300_000_000),
        EngineRow(spec: .wine1119, isInstalled: true, isDefault: false, games: ["50300"], size: 1_280_000_000),
        EngineRow(spec: .wine1117, isInstalled: false, isDefault: false, games: [], size: nil),
    ]

    /// The game page once a second engine is installed, with the game on the default or pinned.
    private static func wineVersion(pin: EngineSpec?, justMoved: Bool = false) -> Fixture {
        let copy = EnvironmentCopy.Info(made: Date(timeIntervalSince1970: 1_794_980_400), fromWine: "11.23", toWine: "11.19")
        return Fixture(status: ready, library: library, selection: .game(lego.appID), layerUsage: [lego.appID: .d3dMetal],
                       engines: twoEngines, gameEngines: [lego.appID: GameEngine(pin: pin, runsOn: pin ?? .wine1123)],
                       environmentCopies: pin == nil ? [:] : [lego.appID: copy], recentlyMoved: justMoved ? [lego.appID] : [])
    }

    /// An old Direct3D 9 game's page in each state of its Fixed Window row.
    private static func fixedWindow(size: FixedWindow.Size?, refused: Bool = false, started: Bool = true, running: Bool = false) -> Fixture {
        let game = silentHunterInstalled
        return Fixture(status: ready, library: Library(installed: [lego, game], notInstalled: [specOps]), selection: .game(game.appID),
                       layerUsage: started ? [game.appID: .wineOwn] : [:],
                       fixedWindows: size.map { [game.appID: $0] } ?? [:],
                       gamesWithEnvironment: started ? [lego.appID, game.appID] : [lego.appID],
                       runningGames: running ? [game.appID] : [],
                       refusedScreenSize: refused ? [game.appID] : [])
    }

    private static let ready = status()
    private static func ready(on engine: EngineSpec) -> TanninStatus { status(engine: engine) }
    private static let steamUpdated = status(addonLoaded: false)
    private static let steamPlayOff = status(steamPlay: .off, addonLoaded: nil)
    private static let noToolkit = status(d3dMetal: nil)
    private static let nothingInstalled = status(steamPlay: .off, addonLoaded: nil, d3dMetal: nil, engineInstalled: false)

    /// The game page with a layer chosen by hand, and what the game last ran on.
    private static func chosen(_ options: String, ran: LayerUsage?) -> Fixture {
        let game = game(lego.appID, lego.name, install: .installed, size: lego.sizeOnDisk, options: options, is32Bit: false)
        return Fixture(status: ready, library: Library(installed: [game], notInstalled: [silentHunter, specOps]),
                       selection: .game(game.appID), layerUsage: ran.map { [game.appID: $0] } ?? [:])
    }

    private static func thirtyTwoBit(ran: LayerUsage) -> Fixture {
        Fixture(status: ready, library: Library(installed: [lego, specOpsInstalled], notInstalled: [silentHunter]),
                selection: .game(specOpsInstalled.appID), layerUsage: [specOpsInstalled.appID: ran])
    }

    private static let newer = UpdateStatus.available(version: "0.11.1")
    private static let offline = UpdateStatus.failed("Your Mac appears to be offline.")

    private static func steamMoved(_ updates: UpdateStatus) -> Fixture {
        Fixture(status: steamUpdated, library: library, selection: .game(lego.appID), updates: updates)
    }

    /// Artwork comes from Steam's own cache on this Mac, when it has the game.
    private static func game(_ appID: String, _ name: String, install: LibraryGame.Install, size: Int64? = nil,
                             options: String = "", is32Bit: Bool? = nil) -> LibraryGame {
        LibraryGame(appID: appID, name: name, install: install, sizeOnDisk: size, launchOptions: options,
                    is32Bit: is32Bit, art: GameArt(appID: appID, paths: .live))
    }

    /// Fixed sample library for public screenshots. Never export a player's play times or log.
    private static func showcase(_ selection: SidebarSelection = .game("1174180"),
                                 state: ProfileReadiness = .ready, options: String = "", register: Bool = false) -> Fixture {
        let games: [(String, String, Int)] = [
            ("1174180", "Red Dead Redemption 2", 43), ("1151640", "Horizon Zero Dawn", 31),
            ("782330", "DOOM Eternal", 24), ("1190460", "Death Stranding", 20),
            ("1091500", "Cyberpunk 2077", 14), ("377160", "Fallout 4", 12),
            ("1449560", "Metro Exodus", 9), ("49520", "Borderlands 2", 3),
            ("1895880", "Ratchet & Clank: Rift Apart", 0), ("292030", "The Witcher 3", 0),
        ]
        let sample = games.map { id, name, hours in
            LibraryGame(appID: id, name: name, install: hours == 0 ? .notInstalled : .installed,
                        sizeOnDisk: id == "1174180" ? 128_320_000_000 : nil,
                        launchOptions: id == "1174180" ? options : "", is32Bit: false,
                        art: GameArt(appID: id, paths: .live), minutesPlayed: hours * 60)
        }
        let titles = Library(installed: sample.filter(\.isInstalled), notInstalled: sample.filter { !$0.isInstalled })
        var value = Fixture(status: ready(on: .wine1123), library: titles, logLines: log, selection: selection)
        let id = "1174180"
        value.status.steamRunning = true
        value.engines = twoEngines
        value.engines[0] = EngineRow(spec: .wine1123, isInstalled: true, isDefault: true,
                                     games: Array(titles.installed.dropLast()).map(\.id), size: 1_300_000_000)
        value.engines[1] = EngineRow(spec: .wine1119, isInstalled: true, isDefault: false, games: ["49520"], size: 1_280_000_000)
        value.gameEngines[id] = GameEngine(pin: nil, runsOn: .wine1123)
        value.gameEngines["49520"] = GameEngine(pin: .wine1119, runsOn: .wine1119)
        value.gamesWithEnvironment = [id]
        value.profileReadiness[id] = state
        if case .install = state {
            let missing = profileSetupFixture(state)
            value.status = missing.status
            value.engines = missing.engines
            value.gameEngines = missing.gameEngines
        }
        if register { value.upkeep = [.gameProfiles] }
        return value
    }

    private static var installingPreview: Fixture {
        let title = game("15210", "Silent Hunter III", install: .installing)
        return Fixture(status: ready, library: Library(installed: [title], notInstalled: []), selection: .game(title.appID))
    }

    private static let longTitle = game("987654321", "The Adventures of a Very Small Boat in a Very Large Ocean — Anniversary Edition",
                                        install: .installed, is32Bit: false)
    private static let lego = game("1544360", "LEGO® Builder's Journey", install: .installed, size: 4_322_970_119,
                                   options: "D3DM_ENABLE_METALFX=1 D3DM_MAX_FPS=60 DXMT_CONFIG=d3d11.preferredMaxFrameRate=60 %command%", is32Bit: false)
    private static let legoCapped = game("1544360", "LEGO® Builder's Journey", install: .installed, size: 4_322_970_119,
                                         options: "D3DM_MAX_FPS=60 DXMT_CONFIG=d3d11.preferredMaxFrameRate=60 %command%", is32Bit: false)
    private static let specOps = game("50300", "Spec Ops: The Line", install: .notInstalled)
    private static let specOpsInstalled = game("50300", "Spec Ops: The Line", install: .installed, size: 7_800_000_000, is32Bit: true)
    private static let silentHunter = game("15210", "Silent Hunter III", install: .notInstalled)
    private static let silentHunterInstalled = game("15210", "Silent Hunter III", install: .installed, size: 2_610_000_000, is32Bit: true)
    private static let legoOnD3DMetal = game("1544360", "LEGO® Builder's Journey", install: .installed, size: 4_322_970_119,
                                             options: "NOTPROTON_ENV_TANNIN_LAYER=d3dmetal D3DM_MAX_FPS=60 %command%", is32Bit: false)
    private static let library = Library(installed: [lego], notInstalled: [silentHunter, specOps])
    private static let threeGames = Library(installed: [lego, silentHunterInstalled, specOpsInstalled], notInstalled: [])
    private static func profileSetupFixture(_ state: ProfileReadiness, stage: ProfileSetupStage? = nil, retry: Bool = false) -> Fixture {
        let id = rdr2.appID
        var fixture = Fixture(status: ready(on: .wine1119), library: Library(installed: [rdr2], notInstalled: []), selection: .game(id))
        fixture.status.steamRunning = true
        fixture.profileReadiness[id] = state
        let onProfileEngine = state == .ready || state == .update
        fixture.gameEngines[id] = GameEngine(pin: onProfileEngine ? .wine1123 : nil, runsOn: onProfileEngine ? .wine1123 : .wine1119)
        fixture.engines = [EngineRow(spec: .wine1119, isInstalled: true, isDefault: true, games: [], size: nil),
                           EngineRow(spec: .wine1123, isInstalled: onProfileEngine, isDefault: false, games: [], size: nil)]
        if let stage {
            fixture.profileSetupID = id
            fixture.profileStage = stage
            if stage == .installing {
                fixture.profileDownload = DownloadProgress(name: "Wine", received: 182_000_000, total: 482_494_327, isVerifying: false)
            }
        }
        if retry { fixture.profileIssues[id] = .download }
        return fixture
    }

    /// The same game after the setup card disappears, with no Wine pin or extra Wine caption.
    private static var readyWithDefaultWine: Fixture {
        let game = game("1174180", "Red Dead Redemption 2", install: .installed, size: 128_320_000_000,
                        options: "MTL_HUD_ENABLED=1 %command%", is32Bit: false)
        let id = game.appID
        var fixture = Fixture(status: ready(on: .wine1123), library: Library(installed: [game], notInstalled: []),
                              selection: .game(id))
        fixture.profileReadiness[id] = .ready
        fixture.gameEngines[id] = GameEngine(pin: nil, runsOn: .wine1123)
        fixture.gamesWithEnvironment = [id]
        fixture.engines[0] = EngineRow(spec: .wine1123, isInstalled: true, isDefault: true, games: [id], size: 1_300_000_000)
        return fixture
    }

    private static var vulkanInventory: Fixture {
        var fixture = readyWithDefaultWine
        fixture.library = Library(installed: fixture.library.installed + [lego], notInstalled: [])
        fixture.selection = .renderers
        fixture.engines[0] = EngineRow(spec: .wine1123, isInstalled: true, isDefault: true,
                                       games: [rdr2.appID, lego.appID], size: 1_300_000_000)
        return fixture
    }

    private static func profileReport(lines: Int) -> Fixture {
        var fixture = readyWithDefaultWine
        fixture.selection = .logs
        fixture.profileReadiness[rdr2.appID] = .update
        fixture.logLines = (0..<lines).map {
            LogLine(id: $0, time: String(format: "23:53:%02d", $0), level: .info, source: "launch", message: "app 1174180 running")
        }
        fixture.preview = .report
        return fixture
    }

    private static func wineReview(_ games: [LibraryGame], staying: [LibraryGame] = [],
                                   blocked: Bool = false, replaceBackup: Bool = false) -> Fixture {
        let library = Library(installed: games + staying, notInstalled: [])
        let backup = EnvironmentCopy.Info(made: Date(timeIntervalSince1970: 1_794_980_400), fromWine: "11.19", toWine: "11.23")
        let moving = games.map { game in
            WineImpact.Entry(id: game.appID, wine: .wine1123, assignment: blocked ? .profile : .followsDefault,
                             hasEnvironment: true, backup: replaceBackup && game.appID == lego.appID ? backup : nil)
        }
        let pinned = staying.map { game in
            WineImpact.Entry(id: game.appID, wine: .wine1123, assignment: .pinned, hasEnvironment: true, backup: nil)
        }
        let impact = WineImpact(operation: blocked ? .remove : .makeDefault, version: blocked ? .wine1123 : .wine1119,
                                fallback: blocked ? .wine1119 : .wine1123, entries: moving + pinned)
        return Fixture(status: ready, library: library, selection: .renderers, engines: twoEngines,
                       wineReview: impact, expandedReview: !staying.isEmpty)
    }

    private static let rdr2 = game("1174180", "Red Dead Redemption 2", install: .installed)

    /// One game on D3DMetal, one drawn by Wine itself, one on DXMT.
    private static let threeGamesUsage: [String: LayerUsage] = [lego.appID: .d3dMetal, silentHunterInstalled.appID: .wineOwn, specOpsInstalled.appID: .dxmt]
    private static let twoGames = Library(installed: [lego, specOpsInstalled], notInstalled: [silentHunter])

    private static let log: [LogLine] = [
        ("23:47:01", LogLine.Level.info, "loader", "notproton 1.2.9 starting in steam_osx"),
        ("23:47:01", .info, "resolver", "Steam build 1794536281, signature set 1794536281"),
        ("23:47:02", .info, "resolver", "18/18 signatures resolved"),
        ("23:47:02", .info, "tools", "registered notproton-tannin-1123 (tannin-1123, rosetta)"),
        ("23:47:02", .info, "install_thread", "ready, 18/18 hooks installed"),
        ("23:47:09", .info, "compat", "wrote 5 file(s) to compatibilitytools.d/notproton-tannin-1123"),
        ("23:52:40", .info, "launch", "app 1544360 starting with notproton-tannin-1123"),
        ("23:52:41", .warning, "launch", "prefix template is older than the runner, rebuilding"),
        ("23:52:55", .info, "launch", "wineserver up, bridge steam.exe started"),
        ("23:52:58", .info, "bridge", "lsteamclient.dll loaded after steamclient64.dll"),
        ("23:53:01", .info, "launch", "app 1544360 running"),
        ("00:41:17", .info, "launch", "app 1544360 exited with status 0"),
    ].enumerated().map { index, line in
        LogLine(id: index, time: line.0, level: line.1, source: line.2, message: line.3)
    }
}
