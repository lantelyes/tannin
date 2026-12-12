import SwiftUI

@main
struct TanninApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @State private var model = AppModel()
    @State private var updates = Updates()
    @AppStorage("showMenuBarItem") private var showMenuBarItem = false

    var body: some Scene {
        Window("Tannin", id: WindowID.main) {
            RootView()
                .tint(Color.duskAccent)
                .onAppear { appDelegate.model = model }
                .environment(model)
                .environment(updates)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 720)
        .defaultLaunchBehavior(model.needsSetupAtLaunch ? .suppressed : .presented)
        .commands {
            SetupCommands()
            UpdatesCommands(updates: updates)
        }

        Window("Set Up Tannin", id: WindowID.setup) {
            SetupView()
                .tint(Color.duskAccent)
                .onAppear { appDelegate.model = model }
                .environment(model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(model.needsSetupAtLaunch ? .presented : .suppressed)

        Settings {
            SettingsView()
                .tint(Color.duskAccent)
                .environment(updates)
        }

        MenuBarExtra(isInserted: $showMenuBarItem) {
            MenuBarContent()
                .environment(model)
                .environment(updates)
        } label: {
            Image(nsImage: MenuBarGlyph.image)
                .accessibilityLabel("Tannin")
        }
    }
}
