import SwiftUI
import TanninCore

/// The game profile is the starting point. A renderer override changes only compatible graphics choices.
struct GameRunsOn: View {
    @Environment(AppModel.self) private var model
    let game: LibraryGame
    @Binding var draft: SettingsDraft
    let history: ProfileHistory?
    let showHistory: () -> Void
    @State private var fetching: EngineSpec?
    @State private var isConfirmingFetch = false
    @State private var wantsD3DMetal = false
    private var is32Bit: Bool? { game.isInstalled ? game.is32Bit : nil }
    private var d3dMetalIsAdded: Bool { model.d3dMetalIsAdded }
    private var edits: GameEdits { model.edits(game) }
    private var state: ProfileReadiness? { model.profileReadiness[game.appID] }
    private var vk: Bool { model.previewRequestsVulkan(game) }
    private var profileEnabled: Bool { edits.profile == true }

    private var description: String {
        guard profileEnabled else { return "Compatibility fixes are off." }
        if state == .off { return "Save to check whether setup is needed." }
        if state == .update { return "An update is available." }
        if state != .ready { return "Finish setup to use this game profile." }
        if game.appID == "1174180" && history?.isDraft != true {
            return vk ? "Rockstar sign-in and Vulkan fixes." : "Rockstar sign-in fixes."
        }
        return "Compatibility fixes for this game."
    }

    var body: some View {
        if let state {
            GameSection {
                GameSettingRow(title: "Game profile", symbol: "wand.and.stars", caption: description) {
                    Toggle("Game profile", isOn: Binding(
                        get: { profileEnabled },
                        set: { enabled in model.update(game) { $0.setProfile(enabled) } }
                    ))
                    .labelsHidden().toggleStyle(.switch)
                    .disabled(model.isBusy || state == .recover || state == .reopen || model.runningGames.contains(game.appID))
                }
                if let history {
                    Divider()
                    HStack {
                        Text(history.isDraft ? "Developer draft" : history.installed.map { "Revision \($0)" } ?? "Revision \(history.available) available")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("What’s New", action: showHistory).buttonStyle(.plain).foregroundStyle(.tint)
                    }
                    .padding(.leading, 32).padding(.vertical, 9).font(.callout)
                }
            }
        }
        Text(state?.needsSetup == true && profileEnabled ? "After setup" : "Next launch")
            .font(.headline).padding(.leading, 4).padding(.top, 2)
        GameSection {
            GameSettingRow(title: "Renderer", symbol: "square.3.layers.3d", caption: caption, reset: reset(.renderer)) {
                if d3dMetalIsMissing, model.hasRendererEngine, is32Bit != true {
                    Button("Add…") { addD3DMetal() }.disabled(!model.canChooseD3DMetal)
                }
                if kosmicKrispIsMissing, model.hasRendererEngine {
                    Button("Install") { Task { await model.addKosmicKrisp() } }
                }
                rendererPicker.labelsHidden().fixedSize()
            }
            .disabled(model.isBusy)
            .onChange(of: d3dMetalIsAdded) { _, added in
                if added, wantsD3DMetal { draft.layer = .d3dMetal }
            }
            .onChange(of: model.isShowingD3DMetalSheet) { _, isShown in
                if !isShown { wantsD3DMetal = false }
            }
            Divider()
            wineVersionRow
                .confirmationDialog(fetching.map { "Install \($0.title)?" } ?? "", isPresented: $isConfirmingFetch, presenting: fetching) { spec in
                    Button("Install") { Task { await model.fetchEngine(spec, for: game.appID) } }
                    Button("Cancel", role: .cancel) {}
                } message: { spec in
                    Text("A \(spec.downloadSize) download. Save your settings afterward to switch this game to it.")
                }
            Divider()
            GameSettingRow(title: "Performance overlay", symbol: "gauge.with.dots.needle.50percent", reset: reset(.overlay)) {
                Toggle("Performance overlay", isOn: $draft.performanceHUD).toggleStyle(.switch).labelsHidden()
            }
            .disabled(model.isBusy)
        }
        if let wanted = model.wantedEngines[game.appID], isInstalled(wanted), edits.wine != wanted, !profileEnabled {
            GameSection {
                GameSettingRow(title: "\(wanted.title) is installed", symbol: "checkmark.circle", caption: "Use it for this game?") {
                    Button("Not Now") { model.forgetWantedEngine(for: game.appID) }
                    Button("Use \(wanted.title)") { stage(wanted) }
                }
            }
            .disabled(model.isBusy)
        }
    }

    private func reset(_ field: PersonalSetting) -> (() -> Void)? {
        guard edits.personalSettings.contains(field) else { return nil }
        return { model.update(game) { $0.reset(field) } }
    }

    private func stage(_ pin: EngineSpec?) {
        model.update(game) { $0.wine = pin }
        model.forgetWantedEngine(for: game.appID)
    }

    private var wineCaption: String? {
        if !game.isInstalled { return "Available after installation." }
        if let progress = download { return "\(engine.runsOn.title) in use. \(progress.caption(includeVersion: true))" }
        if profileEnabled, let history {
            if case let .install(_, bytes) = state, bytes > 0 { return "\(bytes.megabytes) to download" }
            if history.requiredWine != engine.runsOn { return "\(engine.runsOn.title) in use until setup." }
            return "Required by game profile"
        }
        if edits.wine == engine.pin, !engine.pinIsInstalled { return "Not installed. Using \(engine.runsOn.title)." }
        return edits.wine == nil ? "From library" : nil
    }

    @ViewBuilder private var wineVersionRow: some View {
        GameSettingRow(title: "Wine version", symbol: "shippingbox", caption: wineCaption,
                       reset: download == nil && !model.isBusy ? reset(.wine) : nil) {
            if let progress = download {
                if progress.isPaused {
                    Button("Resume") { Task { await model.installEngine(progress.spec) } }.disabled(model.isBusy)
                } else {
                    Button("Pause") { model.pauseDownloads() }.disabled(progress.download?.isVerifying == true)
                }
            } else if profileEnabled {
                Label((history?.requiredWine ?? engine.runsOn).wine, systemImage: "lock")
                    .help("Turn off Game profile to select a different Wine version.")
            } else if !game.isInstalled {
                Text(defaultEngine.wine)
            } else {
                if let pin = engine.pin, pin == edits.wine, !engine.pinIsInstalled {
                    Button("Install") { Task { await model.installEngine(pin) } }.disabled(model.isBusy)
                }
                winePicker.labelsHidden().fixedSize()
            }
        }
        if let fraction = download?.fraction {
            ProgressView(value: fraction).accessibilityLabel("Wine download").padding(.bottom, 8)
        }
    }
    // MARK: Wine version

    /// The pop-up's entries: follow the default, or one engine.
    private enum WineChoice: Hashable {
        case followDefault
        case pinned(EngineSpec)

        var spec: EngineSpec? {
            if case let .pinned(spec) = self { return spec }
            return nil
        }
    }

    private var defaultEngine: EngineSpec { model.engines.first(where: \.isDefault)?.spec ?? .forSetup }
    private var engine: GameEngine { model.gameEngines[game.appID] ?? GameEngine(pin: nil, runsOn: defaultEngine) }

    private func isInstalled(_ spec: EngineSpec) -> Bool { model.engines.contains { $0.spec == spec && $0.isInstalled } }

    /// The download this row is waiting for: a version fetched from here, or the one the game is set to.
    private var download: EngineProgress? {
        guard let progress = model.engineProgress else { return nil }
        let awaited = model.wantedEngines[game.appID] ?? (engine.pinIsInstalled ? nil : engine.pin)
        return progress.spec == awaited ? progress : nil
    }

    private var winePicker: some View {
        Picker(selection: wineChoice) {
            Text("Library (\(defaultEngine.wine))").tag(WineChoice.followDefault)
            Divider()
            ForEach(model.engines) { row in
                if row.isInstalled {
                    Text(row.spec.title).tag(WineChoice.pinned(row.spec))
                } else {
                    PopUpEntry(row.spec.title, detail: "\(row.spec.downloadSize) to download")
                        .tag(WineChoice.pinned(row.spec))
                    // Another engine is built around what setup installs, so there has to be one first.
                    .selectionDisabled(model.status?.engineInstalled != true)
                }
            }
        } label: {
            Text("Wine Version")
            if edits.wine != nil {
                Text("Set for this game only.")
            }
        }
        .disabled(model.isBusy)
    }

    /// Choosing a version does not apply it. An installed one is confirmed by the page, because Steam has to
    /// quit and a copy is made; one that is not installed is fetched first, and the page asks afterwards.
    private var wineChoice: Binding<WineChoice> {
        Binding {
            edits.wine.map(WineChoice.pinned) ?? .followDefault
        } set: { choice in
            guard choice.spec != edits.wine else { return }
            if let spec = choice.spec, !isInstalled(spec) {
                fetching = spec
                isConfirmingFetch = true
            } else {
                stage(choice.spec)
            }
        }
    }

    // MARK: Renderer

    /// The pop-up's entries: the renderers, and without D3DMetal on the Mac the way to add it.
    private enum RendererChoice: Hashable {
        case renderer(GraphicsLayer)
        case addD3DMetal
    }

    /// D3DMetal is what the game is set to, and it is not on this Mac.
    private var d3dMetalIsMissing: Bool { draft.layer == .d3dMetal && !d3dMetalIsAdded }

    private var kosmicKrispIsMissing: Bool { draft.layer == .kosmicKrisp && !model.kosmicKrispIsAdded }

    private var rendererPicker: some View {
        Picker(selection: rendererChoice) {
            option(.automatic, detail: automaticDetail)
            Divider()
            if d3dMetalIsAdded {
                option(.d3dMetal, detail: !model.hasRendererEngine ? "Requires Wine" :
                       (is32Bit == true ? "64-bit games only" : GraphicsLayer.d3dMetal.summary))
                    .selectionDisabled(!model.hasRendererEngine || is32Bit == true)
            }
            option(.dxmt, detail: GraphicsLayer.dxmt.summary)
            option(.dxvk, detail: is32Bit == true ? "64-bit games only" : GraphicsLayer.dxvk.summary)
                .selectionDisabled(is32Bit == true)
            // Offered here once it has been installed from Wine & Graphics, or while a game still asks for it.
            if model.kosmicKrispIsAdded || kosmicKrispIsMissing {
                option(.kosmicKrisp, detail: is32Bit == true ? "64-bit games only" :
                       (kosmicKrispIsMissing ? "Not installed" : GraphicsLayer.kosmicKrisp.summary))
                    .selectionDisabled(is32Bit == true)
            }
            if !d3dMetalIsAdded {
                // What is not on the Mac comes last, and says so.
                if is32Bit == true {
                    option(.d3dMetal, detail: "64-bit games only")
                        .selectionDisabled()
                } else if !model.hasRendererEngine {
                    option(.d3dMetal, detail: "Requires Wine")
                        .selectionDisabled()
                } else if d3dMetalIsMissing {
                    option(.d3dMetal, detail: "From Apple. Not added yet")
                } else {
                    PopUpEntry("D3DMetal", detail: "From Apple. Not added yet")
                        .badge(Text("Add…"))
                        .tag(RendererChoice.addD3DMetal)
                }
            }
        } label: {
            Text("Renderer")
            if let caption {
                Text(caption)
            }
        }
        .disabled(model.isBusy)
    }

    private func option(_ renderer: GraphicsLayer, detail: String) -> some View {
        PopUpEntry(renderer == .automatic && vk ? "Vulkan" : renderer.title, detail: detail)
            .tag(RendererChoice.renderer(renderer))
    }

    /// Choosing D3DMetal while it is not on the Mac opens the sheet that adds it and leaves the renderer as it
    /// was; it becomes D3DMetal once the sheet has added it.
    private var rendererChoice: Binding<RendererChoice> {
        Binding {
            .renderer(draft.layer)
        } set: { choice in
            switch choice {
            case let .renderer(renderer): draft.layer = renderer
            case .addD3DMetal: addD3DMetal()
            }
        }
    }

    private func addD3DMetal() {
        wantsD3DMetal = model.showD3DMetalSheet()
    }

    private var automaticDetail: String {
        if vk { return "From game profile" }
        return switch GraphicsLayer.automaticChoice(is32Bit: is32Bit, toolkitAdded: d3dMetalIsAdded) {
        case let renderer?: "\(renderer.title) for Direct3D"
        case nil: game.isInstalled ? "Chosen when the game starts" : "Chosen once the game is installed"
        }
    }

    private var caption: String? {
        if d3dMetalIsMissing { return "D3DMetal isn’t installed." }
        if kosmicKrispIsMissing { return "KosmicKrisp isn’t installed." }
        if draft.layer == .kosmicKrisp { return "Experimental. Switch back if the game has problems." }
        guard draft.layer == .automatic else { return nil }
        return automaticDetail
    }
}
