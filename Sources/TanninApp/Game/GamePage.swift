import SwiftUI
import TanninCore

struct GameSettingsSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        case general = "General", graphics = "Graphics", advanced = "Advanced"
        var id: String { rawValue }
    }

    private enum Detail { case history, custom }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let selected: LibraryGame
    @State private var tab: Tab
    @State private var detail: Detail?
    @State private var history: ProfileHistory?
    @State private var leaving = false
    @State private var confirmingConflict = false
    @State private var confirmingSave = false
    @State private var playAfterSave = false
    @State private var restore: EnvironmentCopy.Info?
    @State private var showingOptions = false
    @State private var reviewed: GameEdits?
    @State private var reviewedRestart = false

    init(game: LibraryGame, initialTab: Tab = .general) {
        selected = game
        _tab = State(initialValue: initialTab)
    }

    private var id: String { selected.appID }
    private var game: LibraryGame { model.library.game(id) ?? selected }
    private var edits: GameEdits { model.edits(game) }
    private var action: GameAction { model.action(for: game) }
    private var hasEnvironment: Bool { model.gamesWithEnvironment.contains(id) }
    private var fields: [PersonalSetting] { edits.personalSettings }
    private var usesVulkan: Bool { model.previewRequestsVulkan(game) }
    private var steamOpen: Bool { model.status?.steamRunning == true }
    private var subtitle: String {
        switch detail {
        case .history: "Profile history"
        case .custom: "Your settings"
        case nil: "Game Settings"
        }
    }

    private var draft: Binding<SettingsDraft> {
        Binding(get: { SettingsDraft(edits.settings) }, set: { value in
            model.update(game) { $0.settings = value.settings }
        })
    }
    private var size: Binding<FixedWindow.Size?> {
        Binding(get: { edits.window }, set: { value in model.update(game) { $0.window = value } })
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            GameSheetHeader(game: game, title: game.name, subtitle: subtitle, close: requestClose)
            if detail == nil {
                Picker("Game settings", selection: $tab) {
                    ForEach(Tab.allCases) { value in Text(value.rawValue).tag(value) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.large)
                .tint(Color.duskControl)
                .padding(.horizontal, 21).padding(.top, 16)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    content
                }
                .padding(.horizontal, 21).padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(model.isBusy && model.engineProgress == nil)
            .id(subtitle + tab.rawValue)
            .scrollBounceBehavior(.basedOnSize)
            if model.showGameWaitNotice {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(model.gameWaitDescription).lineLimit(2)
                    Spacer()
                    Button("Cancel") { model.waitCancelled = true }
                }.padding()
            }
            Divider()
            footer
        }
        .frame(width: 500, height: 505)
        .task(id: model.profileReadiness[id]) { history = await model.historyForGame(id) }
        .onChange(of: model.account) { dismiss() }
        .interactiveDismissDisabled(edits.changed)
        .sheet(isPresented: $model.isShowingD3DMetalSheet) { AddD3DMetalSheet() }
        .alert(model.errorTitle, isPresented: $model.isShowingErrorInMain) {
            Button("OK") {}
        } message: { Text(model.errorMessage ?? "") }
        .confirmationDialog("Discard your changes?", isPresented: $leaving) {
            Button("Discard Changes", role: .destructive, action: discard)
            Button("Keep Editing", role: .cancel) {}
        }
        .confirmationDialog("Steam settings changed", isPresented: $confirmingConflict) {
            Button("Use My Changes") {
                model.update(game) { $0 = $0.rebased(on: game.settings, window: model.fixedWindows[id]) }
                requestSave(play: playAfterSave)
            }
            Button("Use Steam Settings", role: .destructive) { model.revert(game) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Steam changed this game’s settings while you were editing.") }
        .confirmationDialog(saveTitle, isPresented: $confirmingSave) {
            Button(saveButton, role: replacesBackup ? .destructive : nil) { save(approved: true) }
            Button("Cancel", role: .cancel) {}
        } message: { Text(reviewMessage) }
        .confirmationDialog(missingEngine == nil ? "Restore the backup?" : "Install Wine first?",
                            isPresented: Binding(get: { restore != nil }, set: { if !$0 { restore = nil } }),
                            presenting: restore) { copy in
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
    }

    @ViewBuilder private var content: some View {
        switch detail {
        case .history:
            if let history, !history.entries.isEmpty {
                ForEach(history.entries) { entry in
                    RevisionNotes(entry: entry, installed: history.installed == entry.revision)
                }
            } else { Text("Release notes aren’t available for this profile.").foregroundStyle(.secondary) }
        case .custom:
            GameSection {
                ForEach(fields) { field in
                    if field != fields.first { Divider() }
                    HStack {
                        Text(field.rawValue)
                        Spacer()
                        Text(edits.describe(field)).foregroundStyle(.secondary)
                        Button("Reset") {
                            model.update(game) { $0.reset(field) }
                            if fields.isEmpty { detail = nil }
                        }
                        .accessibilityLabel("Reset \(field.rawValue)")
                    }.padding(.vertical, 10)
                }
            }
            Text("Review your changes in Game Settings before saving. Your other Steam launch options stay in place.")
                .font(.callout).foregroundStyle(.secondary)
        case nil:
            switch tab {
            case .general:
                GameRunsOn(game: game, draft: draft, history: history, showHistory: { detail = .history })
            case .graphics:
                if usesVulkan {
                    GameSection {
                        GameSettingRow(title: "Vulkan", symbol: "square.3.layers.3d",
                                       caption: "Set resolution, VSync and image quality in \(game.name).") { EmptyView() }
                    }
                } else {
                    if game.isInstalled, game.is32Bit != true, action != .running, model.hasRendererEngine,
                       !model.d3dMetalIsAdded, model.neededDirect3D12.contains(id) {
                        GameSection {
                            GameSettingRow(title: "Direct3D 12", symbol: "display",
                                           caption: "The last launch needed D3DMetal for Direct3D 12.") {
                                Button("Add D3DMetal…") { model.showD3DMetalSheet() }
                                    .disabled(!model.canChooseD3DMetal)
                            }
                        }
                    }
                    GameRendererSettings(draft: draft, renderer: model.effectiveLayer(game, settings: edits.settings))
                }
                if let previous = model.layerUsage[id] {
                    LabeledContent("Last launch", value: previous.title).font(.callout).foregroundStyle(.secondary)
                }
            case .advanced: advanced
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let detail {
                if detail == .custom {
                    Button("Reset All") {
                        model.update(game) { $0.resetPersonalSettings() }
                        self.detail = nil
                    }
                }
                Spacer()
                Button("Back to Settings") { self.detail = nil }.keyboardShortcut(.defaultAction).tint(Color.duskControl)
            } else {
                if !fields.isEmpty {
                    Button { self.detail = .custom } label: {
                        HStack(spacing: 3) {
                            Text(fields.count == 1 ? "1 custom setting" : "\(fields.count) custom settings")
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }
                    }.buttonStyle(.plain).foregroundStyle(.tint)
                }
                Spacer(minLength: 0)
                if edits.changed {
                    Button("Discard", action: discard)
                    Button("Save") { requestSave(play: false) }
                        .keyboardShortcut("s", modifiers: .command)
                    if action == .saveAndPlay, !(edits.profileChanged && edits.profile == true) {
                        Button("Save & Play") { requestSave(play: true) }.keyboardShortcut(.defaultAction).tint(Color.duskControl)
                    }
                } else {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).tint(Color.duskControl)
                }
            }
        }
        .disabled(model.isBusy && edits.changed)
        .padding(.horizontal, 21).padding(.vertical, 14)
    }

    @ViewBuilder private var advanced: some View {
        if game.isInstalled, action != .running, hasEnvironment, edits.window == nil,
           model.refusedScreenSize.contains(id) {
            GameSection {
                GameSettingRow(title: "Resolution unavailable", symbol: "display",
                               caption: "The game couldn’t use its requested resolution.") {
                    Button("Try a Fixed Window") { size.wrappedValue = .usual }
                }
            }
        }
        GameSection {
            if game.isInstalled {
                GameSettingRow(title: "Fixed window", symbol: "macwindow", caption: !hasEnvironment ?
                               "Available after the first launch." : action == .running ? "Quit the game to change this." : nil,
                               reset: edits.window == nil ? nil : { model.update(game) { $0.reset(.window) } }) {
                    Picker("Fixed window", selection: size) {
                        Text("Off").tag(FixedWindow.Size?.none)
                        Divider()
                        ForEach(offeredSizes) { value in Text(value.description).tag(Optional(value)) }
                    }.labelsHidden().fixedSize()
                }
                .disabled(!hasEnvironment || action == .running)
                Divider()
                if let copy = model.environmentCopies[id] {
                    GameSettingRow(title: "Windows environment", symbol: "clock.arrow.circlepath",
                                   caption: "Backup from \(copy.made.formatted(date: .abbreviated, time: .shortened))") {
                        Button("Restore…") { restore = copy }.disabled(action == .running || edits.changed)
                    }
                    Divider()
                }
            }
            DisclosureGroup("Steam launch options", isExpanded: $showingOptions) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(launchOptionsPreview).font(.callout.monospaced()).textSelection(.enabled)
                    HStack {
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(launchOptionsPreview, forType: .string)
                        }.disabled(launchOptionsPreview == "None")
                        Button("Show in Steam") { model.showInSteam(game) }
                    }
                }
            }.padding(.vertical, 14)
        }
        if usesVulkan {
            Text("Tannin adds -sgadriver=vulkan when this game starts.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private var offeredSizes: [FixedWindow.Size] {
        let room = NSScreen.main?.visibleFrame.size ?? .zero
        return FixedWindow.sizes(fittingWidth: room.width, height: room.height, including: edits.window)
    }
    private var missingEngine: EngineSpec? {
        guard let restore else { return nil }
        return EngineSpec.all.first { spec in
            spec.wine == restore.fromWine && !model.engines.contains { $0.spec == spec && $0.isInstalled }
        }
    }
    private var launchOptionsPreview: String {
        let changes = model.saving(game)
        let engine = changes.wineChanged ? changes.wine ?? changes.libraryWine ?? model.engine(for: id) : model.engine(for: id)
        let text = changes.editsSteam ? changes.settings.launchOptions(merging: game.launchOptions, engine: engine) : game.launchOptions
        return text.isEmpty ? "None" : text
    }

    private func requestClose() {
        guard !(model.isBusy && edits.changed) else { return }
        if detail != nil { detail = nil }
        else if edits.changed { leaving = true }
        else { dismiss() }
    }
    private func discard() { model.revert(game); dismiss() }

    private var changesVersion: Bool { edits.wineChanged && (edits.wine ?? edits.libraryWine) != edits.originalEngine }
    private var replacesBackup: Bool { changesVersion && edits.originalEnvironment && edits.originalBackup != nil }
    private var saveTitle: String {
        if edits.wineChanged { return "Switch \(game.name) to \(edits.wine?.title ?? "the library default")?" }
        return playAfterSave ? "Restart Steam to save and play?" : "Restart Steam to save?"
    }
    private var saveButton: String {
        if replacesBackup { return "Replace Backup & Save" }
        if edits.wineChanged { return "Save Changes" }
        return "Restart Steam"
    }
    private var reviewMessage: String {
        if edits.wineChanged {
            return WineReview.moveMessage(game: game.name, hasEnvironment: edits.originalEnvironment,
                                          changesVersion: changesVersion, backup: edits.originalBackup, steamOpen: reviewedRestart)
        }
        return playAfterSave ? "\(game.name) will open when Steam restarts." : "Steam will quit and reopen to apply your changes."
    }

    private func requestSave(play: Bool) {
        playAfterSave = play
        reviewed = edits
        reviewedRestart = steamOpen
        if edits.conflicts(with: game.settings, window: model.fixedWindows[id]) { confirmingConflict = true }
        else if edits.wineChanged || model.needsRestart(game) { confirmingSave = true }
        else { save(approved: false) }
    }

    private func save(approved: Bool) {
        let play = playAfterSave
        let approvedRestart = approved && reviewedRestart
        Task {
            guard reviewed == edits else { return }
            if await model.save(game, launch: play, restartApproved: approvedRestart) { dismiss() }
        }
    }
}
