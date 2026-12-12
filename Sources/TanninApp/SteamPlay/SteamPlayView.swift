import SwiftUI
import TanninCore

/// An installed add-on and one successfully loaded by Steam are separate states.
struct SteamPlayView: View {
    @Environment(AppModel.self) private var model
    @Environment(Updates.self) private var updates
    @Environment(\.openURL) private var openURL
    @State private var isConfirmingRemoval = false

    static let removalMessage = "Steam will quit. Tannin may need to download a Valve-signed copy of Steam and will resume Steam updates. Your games, saves, and account stay in place. Windows games need Steam Play to run."

    var body: some View {
        Group {
            if let status = model.status {
                Form {
                    if model.problem == .setupIncomplete {
                        SetupNoticeSection()
                    }
                    if model.hasUpkeepToShow {
                        UpkeepSection()
                    }
                    if model.problem != .setupIncomplete && !issueAlreadyShownInUpkeep {
                        statusSection(status)
                    }
                    if status.steamInstalled {
                        Section {
                            Toggle(isOn: Binding(
                                get: { model.status?.updateFreeze ?? false },
                                set: { on in
                                    guard on != model.status?.updateFreeze else { return }
                                    Task { await model.setUpdateFreeze(on) }
                                }
                            )) {
                                Text("Pause Steam Updates at Launch")
                                Text("Keeps this version of Steam. You’ll miss updates until you turn this off.")
                            }
                            .disabled(model.isBusy)
                        }
                        Section(status.engineInstalled ? "Installed Components" : "Components") {
                            bridge(status)
                            if status.engineInstalled {
                                link("Wine \(status.engineWine)", caption: "Default for games without a version of their own.",
                                     symbol: "shippingbox", route: .renderers)
                                link("Game profiles", caption: profilesCaption,
                                     symbol: "puzzlepiece.extension", route: .activity)
                            }
                        }
                    }
                    if status.steamPlay == .on && !showRemovalInline {
                        Section {
                            LabeledContent("Steam Play") { removeButton }
                        }
                    }
                }
                .formStyle(.grouped)
            } else {
                ProgressView("Checking Steam…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .confirmationDialog("Remove Steam Play?", isPresented: $isConfirmingRemoval) {
            Button("Remove Steam Play", role: .destructive) {
                Task { await model.removeSteamPlay() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.removalMessage)
        }
    }

    private var showRemovalInline: Bool {
        model.health == .ready && model.steamPlayAdd != .adding
    }

    private var removeButton: some View {
        Button("Remove…") { isConfirmingRemoval = true }
            .accessibilityLabel("Remove Steam Play")
            .disabled(model.isBusy)
    }

    private var profilesCaption: String {
        if model.upkeep.contains(.gameProfiles) { return "Registration required" }
        if model.profileSetupID != nil { return "Setting up a game" }
        let pending = model.library.installed.filter { model.profileReadiness[$0.appID]?.needsSetup == true }
        if pending.count == 1, let game = pending.first {
            return model.profileReadiness[game.appID] == .update
                ? "Update available for \(game.name)." : "\(game.name) needs setup."
        }
        if !pending.isEmpty { return "\(pending.count) games need setup." }
        return "No updates pending."
    }

    private func link(_ title: String, caption: String, symbol: String, route: SidebarSelection) -> some View {
        Button {
            model.selection = route
        } label: {
            HStack {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                        Text(caption).font(.callout).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: symbol).foregroundStyle(Color.duskAccent)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// The actionable maintenance notice replaces its generic warning. Keep unrelated issues visible.
    private var issueAlreadyShownInUpkeep: Bool {
        guard model.problem == nil else { return false }
        if case .registrationFailed = model.steamPlayAdd {
            return model.upkeep.contains(.gameProfiles) && model.status?.steamPlay == .on
        }
        guard model.steamPlayAdd == .idle else { return false }
        switch model.upkeepProgress {
        case .failed, .permissionDenied: return true
        default: return false
        }
    }

    private func statusSection(_ status: TanninStatus) -> some View {
        Section {
            if !status.steamInstalled {
                NoticeRow(symbol: .pending, text: "Install Steam and sign in to continue.") {
                    Button("Get Steam") { openURL(URL(string: "https://store.steampowered.com/about/")!) }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.duskControl)
                }
            } else if case .foreign(let value) = status.steamPlay {
                let name = value.split(separator: ":").first.map { URL(fileURLWithPath: String($0)).lastPathComponent }
                VStack(alignment: .leading, spacing: 8) {
                    Label("Another tool changed Steam", systemImage: "exclamationmark.triangle")
                        .fontWeight(.medium)
                    Text("Tannin won’t replace it. Undo the change in the other app, then check again.")
                    if let name, !name.isEmpty {
                        Text("Detected file · \(name)").foregroundStyle(.secondary).font(.callout)
                    }
                    ForeignSteamActions()
                }
            } else if model.problem == .steamUpdated {
                unsupported
            } else if model.steamPlayAdd == .adding {
                ProgressView("Finishing setup…").controlSize(.small)
            } else if model.steamPlayAdd == .refused, status.steamPlay == .off {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Allow Tannin to change Steam").fontWeight(.medium)
                    Text("In System Settings, open Privacy & Security → App Management and turn on Tannin.")
                    SteamPermissionActions { Task { await model.addSteamPlay() } }
                }
            } else if case let .failed(message) = model.steamPlayAdd {
                NoticeRow(symbol: .warning, text: message) {
                    Button("Try Again") { Task { await model.addSteamPlay() } }
                        .disabled(model.isBusy)
                }
            } else if status.steamPlay == .off {
                NoticeRow(symbol: .pending, text: "Steam Play is off.") {
                    Button("Enable Steam Play…") { model.isShowingSteamPlaySheet = true }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.duskControl)
                        .disabled(model.isBusy)
                }
            } else if case let .registrationFailed(message) = model.steamPlayAdd {
                NoticeRow(symbol: .warning, text: message) {
                    Button("Finish Setup") { Task { await model.addSteamPlay() } }
                        .disabled(model.isBusy)
                }
            } else if model.steamPlayAdd == .reopenFailed {
                NoticeRow(symbol: .warning, text: "Steam didn’t reopen. Open Steam to finish setup.") {
                    Button("Open Steam") { Task { await model.addSteamPlay() } }
                        .disabled(model.isBusy)
                }
            } else if model.health.needsAttention {
                StateLabel(model.steamPlayTitle, .warning)
            } else if model.health == .waiting {
                NoticeRow(symbol: .pending, text: model.steamPlayTitle) {
                    if status.steamRunning {
                        Button("Check Again") { Task { await model.refresh() } }
                            .disabled(model.isBusy)
                    } else {
                        Button("Open Steam") { model.openSteam() }
                            .disabled(model.isBusy)
                    }
                }
            } else {
                LabeledContent {
                    if status.steamPlay == .on && showRemovalInline { removeButton }
                } label: {
                    Label {
                        Text(model.steamPlayTitle)
                        Text(status.steamIsNewerThanTested
                            ? "Loaded on a newer Steam version than Tannin has tested."
                            : "You can install Windows games from Steam for Mac.")
                    } icon: { StatusSymbol.ok.image }
                }
            }
        }
    }

    private var unsupported: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(model.steamPlayTitle, systemImage: "exclamationmark.triangle")
                .fontWeight(.medium)
            switch updates.unsupportedAction {
            case .showLogs:
                Text("Steam Play couldn’t load.")
                Button("Open Diagnostics") { model.selection = .logs }
            case .checking:
                ProgressView("Checking for a Tannin update…").controlSize(.small)
            case .install(let version):
                Button("Update Tannin to \(version)…") { updates.checkNow() }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.duskControl)
                    .disabled(!updates.canCheck)
            case .check(let enabled):
                if updates.status == .upToDate {
                    Text("No Tannin update is available yet.")
                } else if case .failed(let reason) = updates.status {
                    Text(reason)
                }
                Button("Check for Tannin Updates…") { updates.checkNow() }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.duskControl)
                    .disabled(!enabled)
            }
        }
    }

    private func bridge(_ status: TanninStatus) -> some View {
        LabeledContent {
            if !status.engineInstalled {
                StateLabel("Not installed", .pending)
            } else if status.runnerProblems.isEmpty {
                StateLabel("Installed", .ok)
            } else {
                StateLabel("Needs attention", .warning)
            }
        } label: {
            Label {
                Text("Steam Bridge \(status.bridgeVersion)")
                Text(status.runnerProblems.isEmpty || !status.engineInstalled
                    ? "Connects Windows games to Steam."
                    : status.runnerProblems.joined(separator: " "))
            } icon: { Image(systemName: "link").foregroundStyle(Color.duskAccent) }
        }
    }
}
