import SwiftUI
import TanninCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Updates.self) private var updates
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var registrationReviewed = false

    private var currentGame: LibraryGame? {
        if case .game(let id) = model.selection { return model.library.game(id) }
        return nil
    }

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .top) {
            Color.duskBackground
            if let currentGame {
                ShowcaseHome(game: currentGame)
            } else {
                destination.padding(.top, 62)
            }
            ShowcaseNavigation(overArtwork: currentGame != nil)
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 780, minHeight: 520)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.showGameWaitNotice {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(model.gameWaitDescription).lineLimit(2)
                    Spacer(minLength: 4)
                    Button("Cancel") { model.waitCancelled = true }
                }
                .padding().background(.bar)
            }
        }
        .task {
            if let folder = Snapshotter.outputFolder {
                await Snapshotter.run(model: model, updates: updates, into: folder,
                                      openWindow: { openWindow(id: $0) }, openSettings: { openSettings() })
            }
        }
        .onChange(of: model.problem, initial: true) { checkIfSteamMoved() }
        .onChange(of: updates.canCheck) {
            if updates.status == .unknown { checkIfSteamMoved() }
        }
        .onChange(of: model.upkeep.first == .gameProfiles, initial: true) {
            guard model.upkeep.first == .gameProfiles, !registrationReviewed, !model.fixtureActive,
                  !model.isBusy, model.problem == nil, model.gamePanel == nil,
                  !model.isShowingD3DMetalSheet, !model.isShowingSteamPlaySheet else { return }
            registrationReviewed = true
            model.showRegistrationReview = true
        }
        .sheet(item: $model.gamePanel) { panel in
            if let game = model.library.game(panel.appID) {
                switch panel {
                case .settings: GameSettingsSheet(game: game)
                case .profile: ProfileReviewSheet(game: game)
                }
            } else {
                VStack(spacing: 14) {
                    Text("This game is no longer in the library.")
                    Button("Done") { model.gamePanel = nil }.keyboardShortcut(.defaultAction)
                }.padding(30)
            }
        }
        .sheet(isPresented: $model.showRegistrationReview) { ProfileRegistrationReview() }
        .sheet(isPresented: $model.isShowingSteamPlaySheet) { SteamPlaySheet() }
        .sheet(isPresented: $model.isShowingD3DMetalSheet.withoutGamePanel(model)) { AddD3DMetalSheet() }
        .alert(model.errorTitle, isPresented: $model.isShowingErrorInMain.withoutGamePanel(model)) {
            Button("OK") {}
        } message: { Text(model.errorMessage ?? "") }
    }

    private func checkIfSteamMoved() {
        if model.problem == .steamUpdated { updates.checkQuietly() }
    }

    @ViewBuilder private var destination: some View {
        switch model.selection {
        case .library: GameLibraryView()
        case .steamPlay, .renderers, .logs, .activity, .general: ManageView()
        case .home, .game, nil:
            if model.status == nil { ProgressView("Checking Steam…").frame(maxHeight: .infinity) }
            else { NoGamesView() }
        }
    }
}

// When a game sheet is in front, it owns its own error and D3DMetal presentations.
private extension Binding where Value == Bool {
    @MainActor func withoutGamePanel(_ model: AppModel) -> Binding<Bool> {
        Binding(get: { model.gamePanel == nil && self.wrappedValue }, set: { value in
            if model.gamePanel == nil { self.wrappedValue = value }
        })
    }
}
