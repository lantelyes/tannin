import SwiftUI
import TanninCore

/// The first-run window: one screen that changes as setup goes. Seven covers run across the top, the same for
/// everyone; the middle holds the one thing to do, or what is happening.
/// Everything shown is worked out from what is on disk, so the window can be closed and reopened at any point.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    /// This window's own sheet, so asking here does not also open one on the main window.
    @State private var isAddingSteamPlay = false
    @AppStorage("setupDetailsExpanded") private var isShowingDetails = false

    var body: some View {
        @Bindable var model = model
        let phase = model.setupPhase

        VStack(spacing: 0) {
            VStack(spacing: 0) {
                SetupCoverBand(pictures: model.setupArt)
                header(phase)
                Group {
                    if model.showGameWaitNotice {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Quit your game to continue setup.")
                            Button("Cancel", role: .cancel) { model.waitCancelled = true }
                        }
                    } else {
                        SetupAction(phase: phase, isAddingSteamPlay: $isAddingSteamPlay, finish: showMyGames)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 30)
            }
            .frame(height: Self.bandHeight)

            if isShowingDetails {
                SetupDetails(phase: phase)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)
            }
            footer(phase)
        }
        .frame(width: 720)
        // The pictures this Mac does not have yet are fetched for the window, not before anyone has opened it.
        .task { await model.loadSetupArt() }
        .sheet(isPresented: $isAddingSteamPlay) {
            SteamPlaySheet(isForSetup: true)
        }
        .alert(model.errorTitle, isPresented: $model.isShowingErrorInSetup) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    /// The height of everything between the title bar and the footer. It is the same in every state, so the
    /// window never changes size except for Details.
    private static let bandHeight: CGFloat = 504

    // MARK: Words

    private func header(_ phase: SetupPhase) -> some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .shadow(color: .black.opacity(0.22), radius: 6, y: 5)
                .accessibilityHidden(true)
            Text(title(phase))
                .font(.title.bold())
                .multilineTextAlignment(.center)
                .padding(.top, 12)
            Text(lead(phase))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 500)
                .padding(.top, 8)
        }
        .padding(.horizontal, 30)
        // The icon sits half over the covers.
        .padding(.top, -40)
    }

    private var gameCount: Int { model.library.all.count }

    private func title(_ phase: SetupPhase) -> String {
        switch phase {
        case .done: "Setup complete"
        case .readyForSteamPlay: "Finish setting up Steam Play"
        case .foreignTool: "Another tool changed Steam"
        case .addingSteamPlay: "Finishing setup…"
        case .steamPlayRefused: "Allow Tannin to change Steam"
        case .steamPlayFailed: "Steam Play couldn’t be enabled"
        case .registrationFailed: "Game profiles need to be registered"
        case .reopenFailed: "Steam didn’t reopen"
        case .paused: "Download paused"
        case .failed: "Setup stopped"
        case .working(let work):
            switch work.stage {
            case .rosetta: "Installing Rosetta"
            case .engineDownload: "Downloading Wine \(EngineSpec.forSetup.wine)"
            case .engineUnpack: "Installing Wine"
            case .bridgePrepare: "Preparing the Steam bridge"
            case .bridgeDownload: "Downloading the Steam bridge"
            case .bridgeBuild: "Installing the Steam bridge"
            }
        case .checking, .steamMissing, .before: "Play Windows games on your Mac"
        }
    }

    private func lead(_ phase: SetupPhase) -> String {
        switch phase {
        case .done:
            return model.setupDestination.caption
        case .readyForSteamPlay:
            return "Wine and the Steam bridge are installed."
        case .steamPlayRefused:
            return "In System Settings, open Privacy & Security → App Management and turn on Tannin. Then return here and try again."
        case .steamPlayFailed(let message), .registrationFailed(let message):
            return message
        case .reopenFailed:
            return "Steam Play is installed. Open Steam to finish setup."
        case .foreignTool:
            return "Tannin won’t replace another tool. Undo the change in the other app, then check again."
        case .working(let work), .paused(let work):
            return work.downloadStep.map { "Download \($0) of 2" } ?? ""
        case .before:
            switch gameCount {
            case 0: return "Tannin lets you install Windows games from Steam."
            case 1: return "One game in your Steam library is Windows-only."
            default: return "\(gameCount) games in your Steam library are Windows-only."
            }
        case .failed, .addingSteamPlay, .checking, .steamMissing: return ""
        }
    }

    // MARK: Footer

    private func footer(_ phase: SetupPhase) -> some View {
        HStack {
            Button {
                isShowingDetails.toggle()
            } label: {
                Label("Details", systemImage: isShowingDetails ? "chevron.down" : "chevron.right")
                    .imageScale(.small)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityValue(isShowingDetails ? "Open" : "Closed")

            Spacer()
            if !model.showGameWaitNotice { corner(phase) }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .frame(height: 44, alignment: .top)
    }

    /// The one button in the corner, which is never the main thing to do.
    @ViewBuilder private func corner(_ phase: SetupPhase) -> some View {
        switch phase {
        case let .working(work):
            Button("Pause") { model.pauseDownloads() }
                .disabled(!work.canPause)
        case .readyForSteamPlay, .foreignTool, .steamPlayRefused, .steamPlayFailed, .registrationFailed, .reopenFailed:
            Button("Not Now", action: showMainWindow)
        case .addingSteamPlay:
            EmptyView()
        case .done:
            if !model.setupIsFirstRun {
                Button("Close") { dismissWindow(id: WindowID.setup) }
            }
        case .checking, .steamMissing, .before, .paused, .failed:
            if model.setupIsFirstRun {
                Button("Quit") { NSApp.terminate(nil) }
            } else {
                Button("Close") { dismissWindow(id: WindowID.setup) }
            }
        }
    }

    private func showMainWindow() {
        openWindow(id: WindowID.main)
        dismissWindow(id: WindowID.setup)
    }

    private func showMyGames() {
        model.showMyGames()
        showMainWindow()
    }
}
