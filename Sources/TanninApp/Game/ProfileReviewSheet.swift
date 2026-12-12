import SwiftUI
import TanninCore

/// An app update, shared tool registration and an individual profile update are independent.
struct ProfileReviewSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let game: LibraryGame
    @State private var history: ProfileHistory?
    @State private var replacement: EnvironmentCopy.Info?
    @State private var submitting = false

    private var id: String { game.appID }
    private var state: ProfileReadiness? { model.profileReadiness[id] }
    private var updating: Bool { state == .update }
    private var customizations: [PersonalSetting] {
        let edits = model.edits(game)
        return edits.personalSettings.filter { $0 != .wine }
    }
    private var title: String {
        switch state {
        case .update: "Update game profile?"
        case .use: "Switch Wine for this game?"
        case .recover: "Resume game setup?"
        case .reopen: "Reopen Steam?"
        case .blocked: "Setup needs attention"
        case .ready: "This game is ready"
        case .off, nil: "Game profile is off"
        default: "Set up game?"
        }
    }
    private var button: String {
        switch state {
        case .update: "Update Profile"
        case .use(let engine): "Use \(engine.title)"
        case .apply: "Apply Profile"
        case .recover: "Resume Setup"
        case .reopen: "Open Steam"
        case .install: model.profileIssues[id] == .download ? "Resume Download" : "Set Up Game"
        case .blocked(let message): message.contains("different Steam compatibility tool") ? "Show in Steam" : "Open Steam Play"
        default: "Done"
        }
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            GameSheetHeader(game: game, title: title, subtitle: game.name, close: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    summary
                    if let state, state.needsSetup { impact(state) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 21).padding(.vertical, 17)
            }
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            HStack {
                if model.showGameWaitNotice {
                    ProgressView().controlSize(.small)
                    Text(model.gameWaitDescription).lineLimit(2)
                    Button("Cancel") { model.waitCancelled = true }
                } else {
                    Spacer()
                    if state?.needsSetup == true { Button("Later") { dismiss() } }
                    Button(button, action: start).keyboardShortcut(.defaultAction)
                        .tint(Color.duskControl)
                        .disabled(model.isBusy || submitting)
                }
            }.padding(.horizontal, 21).padding(.vertical, 14)
        }
        .frame(width: 500, height: updating ? 438 : 370)
        .task(id: state) { history = await model.historyForGame(id) }
        .onChange(of: model.account) { dismiss() }
        .onChange(of: model.profileSetupID) { _, active in
            // The game page owns download progress, pause, retry and completion.
            if submitting && active == id { dismiss() }
        }
        .alert(model.errorTitle, isPresented: $model.isShowingErrorInMain) {
            Button("OK") {}
        } message: { Text(model.errorMessage ?? "") }
        .confirmationDialog("Replace the previous backup?", isPresented: Binding(
            get: { replacement != nil }, set: { if !$0 { replacement = nil } }), presenting: replacement) { copy in
                Button("Replace Backup and Set Up", role: .destructive) { submit(reviewed: copy) }
                Button("Cancel", role: .cancel) {}
            } message: { copy in
                Text(WineReview.moveMessage(game: game.name, hasEnvironment: true, changesVersion: true,
                                            backup: copy, steamOpen: model.status?.steamRunning == true))
            }
    }

    @ViewBuilder private var summary: some View {
        switch state {
        case .update:
            HStack {
                Text("What’s New").font(.headline)
                Spacer()
                if let history, let current = history.installed, current < history.available {
                    Text("Revision \(String(current)) → \(String(history.available))").foregroundStyle(.secondary).font(.callout)
                }
            }
            if let history, !history.additions.isEmpty {
                ForEach(history.additions) { entry in RevisionNotes(entry: entry, installed: false) }
            } else if history?.installed == history?.available, history != nil {
                Text("This refreshes the compatibility files for the current revision.")
            } else {
                Text("This installs the latest compatibility fixes for this game.")
            }
        case .install(let spec, let bytes):
            GameSection {
                GameSettingRow(title: spec.title, symbol: "arrow.down.circle",
                               caption: bytes > 0 ? "\(bytes.megabytes) to download for this game." : "Use the downloaded Wine files.") {
                    EmptyView()
                }
            }
        case .use(let spec):
            Text("This profile requires \(spec.title). Your other games keep their current Wine versions.")
        case .apply:
            Text("Register the compatibility fixes for this game with Steam.")
        case .recover:
            Text("Tannin will continue where setup stopped.")
        case .reopen:
            Text("The profile is installed. Open Steam to finish setup.")
        case .blocked(let message): Text(message)
        case .ready, .off, nil: EmptyView()
        }
    }

    @ViewBuilder private func impact(_ state: ProfileReadiness) -> some View {
        switch state {
        case .blocked, .off, .ready, .reopen: EmptyView()
        default:
            GameSection {
                if !customizations.isEmpty || updating {
                    GameSettingRow(title: "Your settings stay the same", symbol: "checkmark",
                                   caption: unchangedText) { EmptyView() }
                } else {
                    GameSettingRow(title: "Game profile", symbol: "wand.and.stars",
                                   caption: id == "1174180" ? "Adds Rockstar sign-in and compatible graphics fixes." : "Applies compatibility fixes when the game starts.") { EmptyView() }
                }
                if model.status?.steamRunning == true {
                    Divider()
                    GameSettingRow(title: "Steam will restart", symbol: "arrow.triangle.2.circlepath",
                                   caption: "Close any open games first.") { EmptyView() }
                }
            }
            if !updating, let history, model.gamesWithEnvironment.contains(id), history.requiredWine != model.engine(for: id) {
                Text("Tannin will back up this game’s Windows environment before switching Wine.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var unchangedText: String {
        let edits = model.edits(game)
        if customizations.isEmpty { return "Wine, graphics settings and Steam launch options." }
        return customizations.map { "\($0.rawValue) · \(edits.describe($0))" }.joined(separator: "\n")
    }

    private func start() {
        guard !model.edits(game).changed else {
            model.gamePanel = .settings(id)
            return
        }
        switch state {
        case .blocked(let text):
            dismiss()
            if text.contains("different Steam compatibility tool") { model.showInSteam(game) }
            else { model.selection = .steamPlay }
            return
        case .ready, .off, nil: dismiss(); return
        case .use, .install, .recover:
            if model.gamesWithEnvironment.contains(id), let copy = model.environmentCopies[id] {
                replacement = copy
                return
            }
        default: break
        }
        submit(reviewed: nil)
    }

    private func submit(reviewed: EnvironmentCopy.Info?) {
        submitting = true
        Task {
            await model.setUpProfile(id, reviewedBackup: reviewed)
            submitting = false
        }
    }
}
