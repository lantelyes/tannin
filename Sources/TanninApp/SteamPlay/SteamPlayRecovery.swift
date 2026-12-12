import SwiftUI
import TanninCore

/// Only make retry primary after the user has had a chance to change App Management.
struct SteamPermissionActions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var visitedSettings = false
    let retry: () -> Void

    private static let appManagement = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")!

    var body: some View {
        HStack {
            if visitedSettings {
                Button("Open System Settings") { openURL(Self.appManagement) }
                Button("Try Again", action: retry)
                    .buttonStyle(.borderedProminent)
                    .tint(Color.duskControl)
            } else {
                Button("Open System Settings") {
                    openURL(Self.appManagement)
                    visitedSettings = true
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.duskControl)
                Button("Try Again", action: retry)
            }
        }
        .disabled(model.isBusy)
    }
}

/// Only reveal a local absolute path supplied by the Steam installation. When the
/// library isn't available, the plist is the source of the detected setting.
struct ForeignSteamActions: View {
    @Environment(AppModel.self) private var model
    @State private var checking = false

    var body: some View {
        HStack {
            Button("Show in Finder") {
                let source = Self.library(in: model.status) ?? Paths.app.steamInfoPlist
                NSWorkspace.shared.activateFileViewerSelecting([source])
            }
            Button("Check Again") {
                checking = true
                Task {
                    await model.refresh()
                    checking = false
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.duskControl)
        }
        .disabled(checking || model.isBusy)
    }

    static func library(in status: TanninStatus?) -> URL? {
        guard case let .foreign(value) = status?.steamPlay else { return nil }
        for library in value.split(separator: ":") where library.hasPrefix("/") {
            let path = String(library)
            guard FileManager.default.fileExists(atPath: path) else { continue }
            return URL(fileURLWithPath: path)
        }
        return nil
    }
}
