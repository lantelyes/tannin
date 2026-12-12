import SwiftUI
import TanninCore

/// Setup can be closed and reopened. The phase is derived from the current installation.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.colorScheme) private var scheme
    @State private var isAddingSteamPlay = false
    @AppStorage("setupDetailsExpanded") private var isShowingDetails = false

    var body: some View {
        @Bindable var model = model
        let phase = model.setupPhase
        let showingConsentDetails = isShowingDetails && phase == .readyForSteamPlay

        VStack(spacing: 0) {
            GeometryReader { bounds in
                ScrollView {
                    VStack(spacing: 0) {
                        if showingConsentDetails {
                            consentHeading
                        } else {
                            header(phase)
                        }
                        if model.showGameWaitNotice {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text("Quit your game to continue setup.")
                                Button("Cancel", role: .cancel) { model.waitCancelled = true }
                            }
                        } else {
                            SetupAction(phase: phase, isAddingSteamPlay: $isAddingSteamPlay, finish: showMyGames)
                        }
                        if isShowingDetails {
                            SetupDetails(phase: phase)
                                .frame(width: showingConsentDetails ? 530 : 568)
                                .padding(.top, showingConsentDetails ? 10 : 20)
                        }
                    }
                    .padding(.vertical, showingConsentDetails ? 10 : 20)
                    .frame(maxWidth: .infinity, minHeight: bounds.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            footer(phase)
        }
        .frame(width: 780, height: 560)
        .background { sky.ignoresSafeArea() }
        .tint(Color.duskAccent)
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

    private var sky: some View {
        ZStack {
            Color.duskBackground
            RadialGradient(colors: [Color(red: 1, green: 0.72, blue: 0.41).opacity(scheme == .dark ? 0.16 : 0.29), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Color(red: 0.86, green: 0.13, blue: 0.32).opacity(0.24), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 500)
        }
    }

    private func showsCovers(_ phase: SetupPhase) -> Bool {
        guard !isShowingDetails else { return false }
        return switch phase {
        case .before, .done, .checking, .steamMissing: true
        default: false
        }
    }

    /// Keep the full consent text and all five detail rows on screen together.
    private var consentHeading: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 42, height: 42)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title(.readyForSteamPlay))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(lead(.readyForSteamPlay))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 530, alignment: .leading)
        .padding(.bottom, 8)
    }

    private func header(_ phase: SetupPhase) -> some View {
        let fan = showsCovers(phase)
        let size: CGFloat = isShowingDetails ? 62 : phase == .readyForSteamPlay ? 70 : 102
        return VStack(spacing: 0) {
            if fan {
                SetupCoverBand(pictures: model.setupArt)
                    .padding(.bottom, -52)
            }
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.18), radius: 9, y: 6)
                .accessibilityHidden(true)

            Text(title(phase))
                .font(.system(size: isShowingDetails ? 25 : 33, weight: .bold))
                .tracking(-1.05)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, isShowingDetails ? 10 : 19)

            if !lead(phase).isEmpty {
                Text(lead(phase))
                    .font(.system(size: isShowingDetails ? 14 : 16))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 448)
                    .lineSpacing(2)
                    .padding(.top, 11)
            }
        }
        .frame(maxWidth: 630)
        .padding(.bottom, isShowingDetails ? 16 : 22)
    }

    private func title(_ phase: SetupPhase) -> String {
        switch phase {
        case .done:
            switch model.setupDestination {
            case .empty, .scanning: "Tannin is ready."
            default: "Your library is ready."
            }
        case .readyForSteamPlay: "Enable Steam Play?"
        case .foreignTool: "Another tool changed Steam"
        case .addingSteamPlay: "Finishing setup…"
        case .steamPlayRefused: "Allow Tannin to update Steam"
        case .steamPlayFailed: "Steam Play couldn’t be enabled"
        case .registrationFailed: "Register game profiles"
        case .reopenFailed: "Steam didn’t reopen"
        case .paused: "Download paused"
        case .failed: "Setup stopped"
        case .working: "Getting Tannin ready"
        case .checking, .steamMissing, .before: "Play Windows games\nin Steam for Mac."
        }
    }

    private func lead(_ phase: SetupPhase) -> String {
        switch phase {
        case .done:
            return model.setupDestination.caption
        case .readyForSteamPlay:
            return "Quit any open games before you continue."
        case .steamPlayRefused:
            return "In System Settings, open Privacy & Security → App Management. Turn on Tannin, then try again."
        case .steamPlayFailed(let message), .registrationFailed(let message):
            return message
        case .reopenFailed:
            return "Steam Play is installed. Open Steam to finish setup."
        case .foreignTool:
            return "Tannin won’t replace another tool. Undo the change in the other app, then check again."
        case .working(let work):
            return work.downloadStep == nil ? "" : "You can keep using Steam during the download."
        case .before:
            return "Tannin adds Windows support to the Steam app you already use. You’ll review the changes before Steam restarts."
        case .paused, .failed, .addingSteamPlay, .checking, .steamMissing:
            return ""
        }
    }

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

    @ViewBuilder private func corner(_ phase: SetupPhase) -> some View {
        switch phase {
        case .working, .addingSteamPlay:
            EmptyView()
        case .readyForSteamPlay, .foreignTool, .steamPlayRefused, .steamPlayFailed, .registrationFailed, .reopenFailed:
            Button("Not Now", action: showMainWindow)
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
