import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MoveToApplications.offerAtLaunch()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard Snapshotter.outputFolder == nil, let model else { return .terminateNow }
        if model.waitingForGames { model.waitCancelled = true }
        if model.activity != nil || model.engineProgress?.isPaused == false || model.setupProgress?.isPaused == false {
            let alert = NSAlert()
            alert.messageText = "An operation is still in progress"
            alert.informativeText = "Wait for it to finish or pause the download before quitting Tannin."
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return .terminateCancel
        }
        guard !model.drafts.isEmpty else { return .terminateNow }
        let entries = model.drafts.keys
        let games = entries.compactMap { $0.account == model.account ? model.library.game($0.id) : nil }
        let canSave = games.count == entries.count && !model.isBusy && games.allSatisfy {
            !model.edits($0).wineChanged && !model.edits($0).conflicts(with: $0.settings, window: model.fixedWindows[$0.appID])
        }
        let alert = NSAlert()
        alert.messageText = "Save changes before quitting?"
        let restart = games.contains { model.needsRestart($0) }
        if canSave {
            let names = games.map(\.name).sorted().joined(separator: ", ")
            alert.informativeText = names + (restart ? "\nSteam needs to restart to save these changes." : "")
        } else {
            alert.informativeText = "Some changes need review. Return to Tannin to finish saving them or discard all unsaved edits."
        }
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Discard Changes").hasDestructiveAction = true
        if canSave { alert.addButton(withTitle: "Save and Quit") }
        switch alert.runModal() {
        case .alertSecondButtonReturn: return .terminateNow
        case .alertThirdButtonReturn where canSave:
            Task {
                let saved = await model.saveBeforeQuit(games, approvedRestart: restart)
                sender.reply(toApplicationShouldTerminate: saved)
            }
            return .terminateLater
        default: return .terminateCancel
        }
    }
}
