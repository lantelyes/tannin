import SwiftUI
import TanninCore

extension AppModel {
    var hasPendingActivity: Bool {
        hasUpkeepToShow || engineProgress != nil || profileSetupID != nil || activity != nil
            || setupProgress != nil || !pendingInstalls.isEmpty || problem != nil || steamPlayWarning
            || profileReadiness.values.contains(where: \.needsSetup)
            || library.installed.contains(where: { $0.install == .installing })
    }
}

/// Activity reads the transfers in flight instead of duplicating progress into another queue.
struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @Environment(Updates.self) private var updates
    @Environment(\.openWindow) private var openWindow

    private var games: [LibraryGame] {
        model.library.all.filter {
            model.pendingInstalls.contains($0.appID) || $0.install == .installing
                || model.profileSetupID == $0.appID || model.profileReadiness[$0.appID]?.needsSetup == true
        }
    }

    private var hasUpdate: Bool {
        if case .available = updates.status { return true }
        return false
    }

    var body: some View {
        let games = games
        let transfer = model.engineProgress
        Form {
            if let transfer {
                Section("Wine") {
                    wine(transfer)
                }
            }
            if model.setupProgress != nil {
                Section {
                    LabeledContent {
                        Button("Show Setup") { openWindow(id: WindowID.setup) }
                    } label: {
                        Label(model.setupProgress?.isPaused == true ? "Setup paused" : "Setting up Tannin",
                              systemImage: "arrow.down.circle")
                    }
                }
            } else if model.problem != nil || (model.steamPlayWarning && !model.hasUpkeepToShow) {
                Section {
                    LabeledContent {
                        Button("Show Steam Play") { model.selection = .steamPlay }
                    } label: {
                        Label(model.steamPlayTitle, systemImage: "gamecontroller")
                    }
                }
            }
            if model.hasUpkeepToShow { UpkeepSection() }
            if let activity = model.activity, transfer == nil, model.profileSetupID == nil,
               model.setupProgress == nil, !model.hasUpkeepToShow {
                Section {
                    HStack(spacing: 12) {
                        ProgressView().controlSize(.small)
                        Text(activity)
                    }
                }
            }
            if !games.isEmpty {
                Section("Games") {
                    ForEach(games) { game in
                        transferRow(game)
                    }
                }
            }
            if hasUpdate {
                Section("Tannin") { UpdateStatusRow() }
            }
            if model.status == nil {
                ProgressView("Checking Steam…").controlSize(.small)
            } else if !model.hasPendingActivity && !hasUpdate {
                Section {
                    Label {
                        Text("All caught up")
                        Text("No active downloads or pending updates.")
                    } icon: { StatusSymbol.ok.image }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func wine(_ transfer: EngineProgress) -> some View {
        LabeledContent {
            if transfer.isPaused {
                Button("Resume") { Task { await model.installEngine(transfer.spec) } }
                    .disabled(model.isBusy)
            } else if transfer.download?.isVerifying != true {
                Button("Pause") { model.pauseDownloads() }
            }
        } label: {
            Label {
                Text(transfer.spec.title)
                Text(transfer.caption())
                if let fraction = transfer.fraction {
                    ProgressView(value: fraction)
                        .accessibilityLabel(transfer.spec.title)
                }
            } icon: { ComponentTile(kind: .engine) }
        }
    }

    private func profileCaption(_ game: LibraryGame) -> String {
        let id = game.appID
        if model.profileSetupID != id, model.profileReadiness[id] == .update {
            return model.profileIssues[id] == nil ? "Profile update available" : "Profile update paused"
        }
        return model.profileSubtitle(id) ?? "Game profile"
    }

    @ViewBuilder private func transferRow(_ game: LibraryGame) -> some View {
        let installing = game.install == .installing || model.pendingInstalls.contains(game.appID)
        let active = model.profileSetupID == game.appID
        let download = active && model.profileStage == .installing ? model.profileDownload : nil
        LabeledContent {
            if installing {
                Button("View Downloads") { model.showDownloads() }
                    .disabled(model.isBusy)
            } else if model.profileSetupID != game.appID, model.profileReadiness[game.appID]?.needsSetup == true {
                Button("Review…") { model.reviewProfile(for: game) }
            } else {
                if active && model.profileStage == .waitingForGame {
                    Button("Cancel") { model.pauseDownloads() }
                } else if let download, !download.isVerifying {
                    Button("Pause") { model.pauseDownloads() }
                }
                Button("Show Game") { model.reveal(game) }
            }
        } label: {
            Label {
                Text(game.name)
                Text(installing ? "Installing in Steam" : profileCaption(game))
                if let download, !download.isVerifying {
                    Text(download.total.map { "\(download.received.megabytes) of \($0.megabytes)" } ?? download.received.megabytes)
                        .monospacedDigit()
                    if let fraction = download.fraction {
                        ProgressView(value: fraction)
                            .accessibilityLabel(game.name)
                    }
                }
            } icon: {
                Image(systemName: installing ? "arrow.down.circle" : "wand.and.stars")
                    .foregroundStyle(Color.duskAccent)
            }
        }
    }
}
