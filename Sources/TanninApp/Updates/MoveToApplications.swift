import AppKit
import TanninCore

/// The question asked at launch when Tannin is run from anywhere but an Applications folder, and the move itself.
///
/// macOS runs a freshly downloaded app from a hidden read-only copy, and an app cannot update itself from
/// there. Friends are not expected to know that, so Tannin offers to do what dragging it to Applications does.
@MainActor
enum MoveToApplications {
    private struct LocationUnknown: Error, CustomStringConvertible {
        let description = "Tannin couldn’t find where it’s stored."
    }

    /// Only a copy that can update itself has a reason to ask, and a screenshot run never does.
    static func shouldOffer(bundle: Bundle = .main) -> Bool {
        guard Updates.hasFeed(bundle), Snapshotter.outputFolder == nil else { return false }
        return !AppLocation.isInApplicationsFolder(AppLocation.original(of: bundle.bundleURL) ?? bundle.bundleURL)
    }

    static func offerAtLaunch() {
        guard shouldOffer() else { return }
        NSApp.activate()
        do {
            guard let source = AppLocation.original(of: Bundle.main.bundleURL) else { throw LocationUnknown() }
            let move = AppMove(source: source, into: AppMove.applicationsFolder())
            let decision = try move.decision()
            let alreadyRunning = runningCopy(at: move.destination) != nil
            let alert = question(decision: decision, running: alreadyRunning)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            guard try move.decision() == decision else { throw AppMoveError.changed }
            if let running = runningCopy(at: move.destination) {
                if running.activate(options: [.activateAllWindows]) { NSApp.terminate(nil) }
                return
            }
            if case .openInstalled = decision {
                open(move.destination)
            } else if alreadyRunning {
                open(move.destination)
            } else {
                let placed = try move.place(approved: decision)
                open(placed.app, replacement: (move, placed))
            }
        } catch {
            report(String(describing: error))
        }
    }

    private static func runningCopy(at target: URL) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first {
            $0.processIdentifier != ProcessInfo.processInfo.processIdentifier &&
            $0.bundleURL?.standardizedFileURL.path == target.standardizedFileURL.path
        }
    }

    static func question(bundle: Bundle = .main, decision: AppMove.Decision = .install, running: Bool = false) -> NSAlert {
        let location = AppLocation.original(of: bundle.bundleURL) ?? bundle.bundleURL
        let alert = NSAlert()
        switch decision {
        case .install:
            alert.messageText = "Move Tannin to Applications?"
            alert.informativeText = "\(place(of: location)) Move it to Applications to receive updates."
            alert.addButton(withTitle: "Move to Applications")
        case let .openInstalled(installed, incoming):
            alert.messageText = "Open the installed version of Tannin?"
            alert.informativeText = "Applications has Tannin \(installed). You opened \(incoming)."
            alert.addButton(withTitle: "Open Installed Version")
        case let .replace(installed, incoming):
            if running {
                alert.messageText = "Tannin \(installed) is already open"
                alert.informativeText = "Quit the installed copy before replacing it with \(incoming)."
                alert.addButton(withTitle: "Show Installed Version")
            } else {
                alert.messageText = "Update Tannin in Applications?"
                alert.informativeText = "Replace Tannin \(installed) with \(incoming)? The new copy will open from Applications."
                let button = alert.addButton(withTitle: "Replace and Open")
                button.hasDestructiveAction = true
                button.keyEquivalent = ""
            }
        }
        let cancel = alert.addButton(withTitle: "Not Now")
        cancel.keyEquivalent = "\u{1b}"
        return alert
    }

    /// "Tannin is in your Downloads folder."
    private static func place(of app: URL) -> String {
        let folder = app.deletingLastPathComponent().standardizedFileURL
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        return switch folder.path {
        case home.appending(path: "Downloads").path: "Tannin is in your Downloads folder."
        case home.appending(path: "Desktop").path: "Tannin is on your Desktop."
        case home.appending(path: "Documents").path: "Tannin is in your Documents folder."
        default: "Tannin is in the “\(FileManager.default.displayName(atPath: folder.path))” folder."
        }
    }

    private static func open(_ app: URL, replacement: (AppMove, AppMove.Placed)? = nil) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { opened, error in
            let problem = error?.localizedDescription
            let success = opened != nil && error == nil
            Task { @MainActor in
                if success {
                    replacement?.0.retireSource()
                    NSApp.terminate(nil)
                } else {
                    if let (move, placed) = replacement { move.undo(placed) }
                    report(problem ?? "The installed copy didn’t open.")
                }
            }
        }
    }

    private static func report(_ problem: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Tannin couldn’t open the copy in Applications"
        alert.informativeText = problem
        alert.runModal()
    }
}
