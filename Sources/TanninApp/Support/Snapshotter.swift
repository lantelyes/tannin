import SwiftUI
import TanninCore

/// Development aid: when TANNIN_SNAPSHOT_DIR is set, the app walks its own screens in light and dark,
/// writes each one as a PNG, and quits. An app may draw its own window, so this needs no screen-recording permission.
/// States this Mac is not in are shown from prepared data (`Fixture`); nothing outside the app is changed.
@MainActor
enum Snapshotter {
    static var outputFolder: URL? {
        ProcessInfo.processInfo.environment["TANNIN_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }
    }

    static func run(model: AppModel, updates: Updates, into folder: URL,
                    openWindow: (String) -> Void, openSettings: () -> Void) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? await Task.sleep(for: .milliseconds(600))
        let minimum = ProcessInfo.processInfo.environment["TANNIN_SNAPSHOT_MINIMUM"] == "1"
        let large = ProcessInfo.processInfo.environment["TANNIN_SNAPSHOT_LARGE"] == "1"
        let size = minimum ? NSSize(width: 780, height: 520) : large ? NSSize(width: 1240, height: 800) : NSSize(width: 1120, height: 720)
        window(WindowID.main)?.setContentSize(size)
        // Controls are drawn greyed in a window that is not in front, so bring the app forward for its pictures.
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate(ignoringOtherApps: true)

        let appearances = [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)]
        // TANNIN_SNAPSHOT_ONLY=setup goes straight to the setup window.
        let setupOnly = only?.hasPrefix("setup") == true
        for (name, appearance) in appearances where !setupOnly {
            NSApp.appearance = NSAppearance(named: appearance)

            if only == nil && cases == nil {
                await model.showLiveData()
                await capture(WindowID.main, to: folder.appending(path: "live-\(name).png"))
            }

            for scenario in Fixture.mainWindowScenarios where includes(scenario.name) {
                model.show(scenario.fixture)
                updates.show(scenario.fixture.updates)
                if scenario.name.hasPrefix("menu-") {
                    let menu = NSHostingMenu(rootView: MenuBarContent().environment(model).environment(updates))
                    try? await Task.sleep(for: .milliseconds(200))
                    let items = describe(menu)
                    try? items.write(to: folder.appending(path: "\(scenario.name)-\(name).txt"), atomically: true, encoding: .utf8)
                    continue
                }
                switch scenario.name {
                case "showcase-settings", "showcase-custom": model.gamePanel = .settings("1174180")
                case "showcase-profile": model.gamePanel = .profile("1174180")
                case "showcase-registration": model.showRegistrationReview = true
                default: break
                }
                let isSheet = model.gamePanel != nil || model.showRegistrationReview || scenario.fixture.isShowingSteamPlaySheet || scenario.fixture.d3dMetalAdd != nil
                    || model.isReviewingReport || model.previewImpact != nil
                await capture(WindowID.main, to: folder.appending(path: "\(scenario.name)-\(name).png"), sheet: isSheet)
                if isSheet {
                    #if DEBUG
                    if ProcessInfo.processInfo.environment["TANNIN_SNAPSHOT_KEYBOARD"] == "1",
                       let sheet = window(WindowID.main)?.attachedSheet {
                        await checkKeyboard(sheet, to: folder.appending(path: "\(scenario.name)-\(name)"))
                    }
                    #endif
                    model.gamePanel = nil
                    model.showRegistrationReview = false
                    model.previewImpact = nil
                    model.isReviewingReport = false
                    model.isShowingSteamPlaySheet = false
                    model.isShowingD3DMetalSheet = false
                    try? await Task.sleep(for: .milliseconds(600))
                }
            }

            if only == nil, cases == nil, !drawsItself { captureQuestion(to: folder.appending(path: "move-\(name).png")) }
        }
        if only != nil || cases != nil, !setupOnly { return NSApp.terminate(nil) }

        if !setupOnly {
            openSettings()
            for (name, appearance) in appearances {
                NSApp.appearance = NSAppearance(named: appearance)
                for scenario in Fixture.settingsScenarios {
                    updates.show(scenario.updates)
                    await capture(settingsWindowID, to: folder.appending(path: "settings-\(scenario.name)-\(name).png"))
                }
            }
            window(settingsWindowID)?.close()
            updates.show(nil)
        }

        // Whether Details are open is the person's own setting; it is put back as it was afterwards.
        let detailsKey = "setupDetailsExpanded"
        let detailsWereOpen = UserDefaults.standard.object(forKey: detailsKey)
        UserDefaults.standard.set(false, forKey: detailsKey)
        if cases != nil, let first = Fixture.setupScenarios.first(where: { includes($0.name) }) {
            model.show(first.fixture)
        }
        openWindow(WindowID.setup)
        if setupOnly { window(WindowID.main)?.orderOut(nil) }
        for (name, appearance) in appearances {
            NSApp.appearance = NSAppearance(named: appearance)
            // The window as it is on this Mac right now, with this Mac's own library. Not a picture to publish.
            UserDefaults.standard.set(false, forKey: detailsKey)
            if cases == nil {
                await model.showLiveData()
                await capture(WindowID.setup, to: folder.appending(path: "setup-live-\(name).png"))
            }
            for scenario in Fixture.setupScenarios where includes(scenario.name) {
                UserDefaults.standard.set(scenario.fixture.showsSetupDetails, forKey: detailsKey)
                model.show(scenario.fixture)
                await capture(WindowID.setup, to: folder.appending(path: "\(scenario.name)-\(name).png"))
            }
        }
        UserDefaults.standard.set(detailsWereOpen, forKey: detailsKey)
        NSApp.terminate(nil)
    }

    #if DEBUG
    /// Keep sample keystrokes in this process and in the presented example sheet.
    private static func checkKeyboard(_ sheet: NSWindow, to file: URL) async {
        func press(_ code: UInt16, _ text: String, modifiers: NSEvent.ModifierFlags = []) {
            guard sheet.sheetParent != nil else { return }
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers,
                                                timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: sheet.windowNumber, context: nil, characters: text,
                                                charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) {
                    sheet.sendEvent(event)
                }
            }
        }
        if !file.lastPathComponent.contains("d3dmetal") {
            for _ in 0..<6 {
                press(48, "\t")
                try? await Task.sleep(for: .milliseconds(100))
                press(119, "\u{f72b}", modifiers: .function)
                try? await Task.sleep(for: .milliseconds(110))
            }
            await screenshot(drawsItself ? sheet : (sheet.sheetParent ?? sheet), to: file.appendingPathExtension("end.png"))
        }
        press(53, "\u{1b}")
        try? await Task.sleep(for: .milliseconds(550))
        let state = sheet.sheetParent == nil ? "dismissed" : "still attached"
        try? state.write(to: file.appendingPathExtension("escape.txt"), atomically: true, encoding: .utf8)
    }
    #endif

    /// TANNIN_SNAPSHOT_ONLY=game-fixed photographs only the main window's scenarios whose names start that way.
    private static var only: String? { ProcessInfo.processInfo.environment["TANNIN_SNAPSHOT_ONLY"] }

    /// Exact names allow a repeatable review without entering any live screens.
    private static var cases: Set<String>? {
        ProcessInfo.processInfo.environment["TANNIN_SNAPSHOT_CASES"].map { Set($0.split(separator: ",").map(String.init)) }
    }

    private static func includes(_ name: String) -> Bool {
        cases?.contains(name) ?? only.map { name.hasPrefix($0) } ?? true
    }

    /// Read the native menu without invoking any command.
    private static func describe(_ menu: NSMenu, indent: String = "") -> String {
        menu.update()
        return menu.items.filter { !$0.isSeparatorItem }.map { item in
            let label = "\(indent)\(item.isEnabled ? "enabled" : "disabled")  \(item.title)\n"
            return label + (item.submenu.map { describe($0, indent: indent + "  ") } ?? "")
        }.joined()
    }

    /// The name SwiftUI gives the window of a `Settings` scene.
    private static let settingsWindowID = "com_apple_SwiftUI_Settings_window"

    /// SwiftUI names each window after its scene, sometimes with a suffix.
    private static func window(_ id: String) -> NSWindow? {
        NSApp.windows.first { $0.isVisible && $0.canBecomeMain && ($0.identifier?.rawValue.hasPrefix(id) ?? false) }
    }

    /// The question about moving to Applications, run the way it is at launch and dismissed once photographed.
    /// While it is up only the run loop's own timers fire, so the picture is taken from one, not from a task.
    /// The system draws an alert across two windows, so the picture is of that part of the screen: the alert
    /// and the main window behind it.
    private static func captureQuestion(to file: URL) {
        let question = MoveToApplications.question()
        let path = file.path
        let timer = Timer(timeInterval: 0.9, repeats: false) { _ in
            MainActor.assumeIsolated {
                let frame = question.window.frame.insetBy(dx: -70, dy: -50)
                // screencapture measures from the top of the main display; AppKit measures from the bottom.
                let top = (NSScreen.screens.first?.frame.height ?? 0) - frame.maxY
                let region = [frame.minX, top, frame.width, frame.height].map { String(Int($0)) }.joined(separator: ",")
                _ = try? Shell.run("/usr/sbin/screencapture", ["-x", "-R", region, path])
                NSApp.abortModal()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        question.runModal()
    }

    private static func capture(_ id: String, to file: URL, sheet: Bool = false) async {
        window(id)?.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(sheet ? 1200 : 900))
        guard let window = window(id) else {
            FileHandle.standardError.write(Data("no window \(id): \(NSApp.windows.map { $0.identifier?.rawValue ?? "?" })\n".utf8))
            return
        }
        await screenshot(drawsItself && sheet ? window.attachedSheet ?? window : window, to: file)
    }

    /// With TANNIN_SNAPSHOT_DRAW=1 the app draws its windows into the pictures itself. The system's capture
    /// gives nothing while the screen is locked; this still works then, at the cost of glass and materials,
    /// which come out flat. Good for checking layout and wording, not for comparing looks.
    private static var drawsItself: Bool { ProcessInfo.processInfo.environment["TANNIN_SNAPSHOT_DRAW"] == "1" }

    private static func draw(_ window: NSWindow, to file: URL) {
        guard let view = window.contentView?.superview ?? window.contentView,
              let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: picture)
        try? picture.representation(using: .png, properties: [:])?.write(to: file)
    }

    /// The system's own window capture, so glass, materials and the toolbar come out as they look on screen.
    /// A sheet is part of its parent window's picture.
    private static func screenshot(_ window: NSWindow, to file: URL) async {
        if drawsItself { return draw(window, to: file) }
        let number = String(window.windowNumber)
        let path = file.path
        _ = await Task.detached {
            try? Shell.run("/usr/sbin/screencapture", ["-x", "-o", "-l", number, path])
        }.value
    }
}
