import SwiftUI
import TanninCore

struct GamePage: View {
    @Environment(AppModel.self) private var model
    let game: LibraryGame
    @State private var move: Move?
    @State private var restore: EnvironmentCopy.Info?
    @State private var confirmingRestart = false
    @State private var playAfterSave = false
    @State private var confirmingConflict = false
    @State private var showingOptions = false
    @FocusState private var focusWindow: Bool

    private struct Move {
        let spec: EngineSpec?
        let backup: EnvironmentCopy.Info?
        let changesVersion: Bool
        let replaces: Bool
    }

    private var id: String { game.appID }
    private var action: GameAction { model.action(for: game) }
    private var edits: GameEdits { model.edits(game) }
    private var draft: Binding<SettingsDraft> {
        Binding(get: { SettingsDraft(edits.settings) }, set: { value in
            model.update(game) { $0.settings = value.settings }
        })
    }
    private var size: Binding<FixedWindow.Size?> {
        Binding(get: { edits.window }, set: { value in model.update(game) { $0.window = value } })
    }
    private var hasEnvironment: Bool { model.gamesWithEnvironment.contains(id) }
    private var readiness: ProfileReadiness? { model.profileReadiness[id] }
    private var lastBackup: EnvironmentCopy.Info? { model.environmentCopies[id] }
    private var steamOpen: Bool { model.status?.steamRunning == true }
    private var target: String {
        if let spec = move?.spec { return spec.title }
        return "the default, " + (model.engines.first(where: \.isDefault)?.spec ?? .forSetup).title
    }
    private var missingEngine: EngineSpec? {
        guard let restore else { return nil }
        return EngineSpec.all.first { spec in
            spec.wine == restore.fromWine && !model.engines.contains { $0.spec == spec && $0.isInstalled }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            GameHero(game: game) {
                mainAction.labelStyle(.titleAndIcon)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .disabled(model.isBusy)
            }
            HStack {
                GameStatusLine(game: game)
                Spacer(minLength: 4)
                if edits.changed {
                    Button("Revert") { model.revert(game) }
                    Button("Save Changes") { requestSave(play: false) }
                        .keyboardShortcut("s", modifiers: .command)
                }
            }
            .disabled(model.isBusy)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            settings
        }
        .navigationTitle(game.name)
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar { toolbar }
        .confirmationDialog("Switch \(game.name) to \(target)?", isPresented: presenting($move), presenting: move) { choice in
            Button(choice.replaces ? "Replace Backup and Switch" : "Switch", role: choice.replaces ? .destructive : nil) {
                Task { await model.moveGame(id, to: choice.spec, reviewedBackup: choice.backup) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { choice in
            Text(WineReview.moveMessage(game: game.name, hasEnvironment: hasEnvironment,
                                       changesVersion: choice.changesVersion, backup: choice.backup, steamOpen: steamOpen))
        }
        .confirmationDialog(missingEngine == nil ? "Restore the backup?" : "Install Wine first?",
                            isPresented: presenting($restore), presenting: restore) { copy in
            if let missingEngine {
                Button("Install \(missingEngine.title)") { Task { await model.installEngine(missingEngine) } }
            } else if EngineSpec.all.contains(where: { $0.wine == copy.fromWine }) {
                Button("Restore Backup", role: .destructive) {
                    Task { await model.restoreGame(id, reviewedBackup: copy) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { copy in
            if !EngineSpec.all.contains(where: { $0.wine == copy.fromWine }) || missingEngine != nil {
                Text("This backup needs Wine \(copy.fromWine). Restore it after installing that version.")
            } else {
                Text(WineReview.restoreMessage(game: game.name, backup: copy, steamOpen: steamOpen))
            }
        }
        .confirmationDialog("Steam settings changed", isPresented: $confirmingConflict) {
            Button("Use My Changes") {
                model.update(game) { $0 = $0.rebased(on: game.settings, window: model.fixedWindows[id]) }
                requestSave(play: playAfterSave)
            }
            Button("Use Steam Settings", role: .destructive) { model.revert(game) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Steam changed this game’s settings while you were editing. Choose which settings to keep.")
        }
        .confirmationDialog(playAfterSave ? "Restart Steam to save and play?" : "Restart Steam to save?",
                            isPresented: $confirmingRestart) {
            Button("Restart Steam") { save(approved: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(playAfterSave ? "\(game.name) will open when Steam restarts." : "Steam will quit and reopen to apply your changes.")
        }
    }

    private func presenting<T>(_ binding: Binding<T?>) -> Binding<Bool> {
        Binding(get: { binding.wrappedValue != nil }, set: { if !$0 { binding.wrappedValue = nil } })
    }

    private func requestMove(to spec: EngineSpec?) {
        let change = model.engine(for: id) != (spec ?? model.engines.first(where: \.isDefault)?.spec ?? .forSetup)
        move = Move(spec: spec, backup: lastBackup, changesVersion: change,
                    replaces: change && hasEnvironment && lastBackup != nil)
    }

    @ViewBuilder private var notices: some View {
        if let problem = model.problem {
            NoticeRow(symbol: .warning, text: problem.explanation) {
                Button("Open Steam Play") { model.selection = .steamPlay }
            }
        } else if let readiness, action == .setup {
            GameProfileSetupCard(id: id, readiness: readiness)
        } else if action == .openSteam {
            Text("Open Steam, then try again.").foregroundStyle(.secondary)
        } else if action == .retry, let message = model.profileFailure(id) {
            NoticeRow(symbol: .warning, text: message)
        } else if action == .retry {
            Text("Tannin couldn’t confirm the launch. Check Steam before trying again.").foregroundStyle(.secondary)
        }
        if let wanted = model.wantedEngines[id], model.gameEngines[id]?.runsOn != wanted,
           model.engines.contains(where: { $0.spec == wanted && $0.isInstalled }) {
            NoticeRow(symbol: .info, text: "\(wanted.title) is installed. Use it for this game?") {
                Button("Not Now") { model.forgetWantedEngine(for: id) }
                Button("Switch…") { requestMove(to: wanted) }
            }
        }
        if model.recentlyMoved.contains(id), let engine = model.gameEngines[id], let lastBackup {
            NoticeRow(symbol: .info, text: "This game now uses \(engine.runsOn.title).") {
                Button("Restore Backup…") { restore = lastBackup }
            }
        }
        if action != .running, hasEnvironment, edits.window == nil, model.refusedScreenSize.contains(id) {
            NoticeRow(symbol: .warning, text: "The game couldn’t use its requested resolution.") {
                Button("Try a Fixed Window") {
                    size.wrappedValue = .usual
                    focusWindow = true
                }
            }
        }
        if game.isInstalled, action != .running, model.hasRendererEngine, !model.d3dMetalIsAdded, model.neededDirect3D12.contains(id),
           !model.previewRequestsVulkan(game) {
            NoticeRow(symbol: .warning, text: "This game needs D3DMetal for Direct3D 12.") {
                Button("Add D3DMetal…") { model.showD3DMetalSheet() }
                    .disabled(!model.canChooseD3DMetal)
            }
        }
    }

    private var settings: some View {
        Form {
            // An empty leading Section makes a grouped macOS Form draw the next header as a row.
            // Emit only the notices that have content.
            notices
            GameRunsOn(game: game, draft: draft, requestMove: requestMove)
            if !(edits.settings.layer == .automatic && model.previewRequestsVulkan(game)) {
                GameRendererSettings(draft: draft, renderer: model.effectiveLayer(game, settings: edits.settings))
            }
            Section {
                Toggle("Performance Overlay", isOn: draft.performanceHUD)
                if game.isInstalled {
                    Picker(selection: size) {
                        Text("Off").tag(FixedWindow.Size?.none)
                        Divider()
                        ForEach(offeredSizes) { value in Text(value.description).tag(Optional(value)) }
                    } label: {
                        Text("Fixed Window")
                        Text(!hasEnvironment ? "Available after the first launch." : action == .running ?
                             "Quit the game to change this." : "Run the game in a window of this size.")
                    }
                    .focused($focusWindow)
                    .disabled(!hasEnvironment || action == .running)
                }
                DisclosureGroup(isExpanded: $showingOptions) {
                    Text(launchOptionsPreview).font(.callout.monospaced()).textSelection(.enabled)
                    HStack {
                        Button("Copy") { copyOptions() }.disabled(launchOptionsPreview == "None")
                        Button("Show in Steam") { model.showInSteam(game) }
                    }
                } label: {
                    LabeledContent("Launch Options", value: edits.changed ? "Preview" : "")
                }
            } header: { Text("Advanced") } footer: {
                if !game.isInstalled { Text("These settings apply once the game is installed.") }
            }
        }
        .formStyle(.grouped)
        .disabled(model.isBusy && model.profileSetupID != id)
    }

    private var offeredSizes: [FixedWindow.Size] {
        let room = NSScreen.main?.visibleFrame.size ?? .zero
        return FixedWindow.sizes(fittingWidth: room.width, height: room.height, including: edits.window)
    }

    private var launchOptionsPreview: String {
        let changes = model.saving(game)
        let text = changes.original == changes.settings ? game.launchOptions :
            changes.settings.launchOptions(merging: game.launchOptions, engine: model.engine(for: id))
        return text.isEmpty ? "None" : text
    }

    private func copyOptions() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(launchOptionsPreview, forType: .string)
    }

    @ViewBuilder private var mainAction: some View {
        switch action {
        case .running: Button("Show in Steam") { model.showInSteam(game) }
        case .starting, .checking: ProgressView().controlSize(.small).tint(.white).accessibilityLabel(action.status)
        case .blocked, .setup: EmptyView()
        case .install: Button("Install in Steam", systemImage: "arrow.down.circle") { model.install(game) }
        case .installing: Button("View Downloads") { model.showDownloads() }
        case .saveAndPlay: Button("Save and Play", systemImage: "play.fill") { requestSave(play: true) }
        case .play: Button("Play", systemImage: "play.fill") { model.play(game) }
        case .retry: Button("Try Again", systemImage: "arrow.clockwise") { model.play(game) }
        case .openSteam: Button("Open Steam") { model.openSteam() }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarSpacer(.flexible)
        ToolbarItem(placement: .primaryAction) {
            Menu("More", systemImage: "ellipsis") {
                Button("Show in Steam") { model.showInSteam(game) }
                if let folder = game.installFolder {
                    Button("Show Game Files in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                }
                if let lastBackup {
                    Divider()
                    Button("Restore Windows Environment…") { restore = lastBackup }
                        .disabled(model.isBusy || action == .running)
                }
                Divider()
                Button("Copy Launch Options") { copyOptions() }.disabled(launchOptionsPreview == "None")
            }
        }
    }

    private func requestSave(play: Bool) {
        playAfterSave = play
        if edits.conflicts(with: game.settings, window: model.fixedWindows[id]) { confirmingConflict = true }
        else if model.needsRestart(game) { confirmingRestart = true }
        else { save(approved: false) }
    }

    private func save(approved: Bool) {
        let play = playAfterSave
        Task { await model.save(game, launch: play, restartApproved: approved) }
    }
}
