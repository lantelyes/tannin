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
                    if model.problem != .setupIncomplete && !registrationAlreadyShown {
                        statusSection(status)
                    }
                    if status.steamInstalled {
                        Section("Steam") {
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
                            bridge(status)
                        }
                    }
                    if status.steamPlay == .on {
                        Section("Manage") {
                            LabeledContent("Steam Play") {
                                Button("Remove…") { isConfirmingRemoval = true }
                                    .accessibilityLabel("Remove Steam Play")
                                    .disabled(model.isBusy)
                            }
                        }
                    }
                }
                .formStyle(.grouped)
            } else {
                ProgressView("Checking Steam…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Steam Play")
        .confirmationDialog("Remove Steam Play?", isPresented: $isConfirmingRemoval) {
            Button("Remove Steam Play", role: .destructive) {
                Task { await model.removeSteamPlay() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.removalMessage)
        }
    }

    private var registrationAlreadyShown: Bool {
        if model.problem == nil, case .registrationFailed = model.steamPlayAdd {
            return model.upkeep.contains(.gameProfiles) && model.status?.steamPlay == .on
        }
        return false
    }

    private func statusSection(_ status: TanninStatus) -> some View {
        Section {
            if !status.steamInstalled {
                NoticeRow(symbol: .pending, text: "Install Steam and sign in to continue.") {
                    Button("Get Steam") { openURL(URL(string: "https://store.steampowered.com/about/")!) }
                        .buttonStyle(.borderedProminent)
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
                Label {
                    Text(model.steamPlayTitle)
                    Text(status.steamIsNewerThanTested
                        ? "Loaded on a newer Steam version than Tannin has tested."
                        : "Loaded when Steam last started.")
                } icon: {
                    StatusSymbol.ok.image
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
                Button("Show Logs") { model.selection = .logs }
            case .checking:
                ProgressView("Checking for a Tannin update…").controlSize(.small)
            case .install(let version):
                Button("Update Tannin to \(version)…") { updates.checkNow() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!updates.canCheck)
            case .check(let enabled):
                if updates.status == .upToDate {
                    Text("No Tannin update is available yet.")
                } else if case .failed(let reason) = updates.status {
                    Text(reason)
                }
                Button("Check for Tannin Updates…") { updates.checkNow() }
                    .buttonStyle(.borderedProminent)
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
            Text("Steam Bridge \(status.bridgeVersion)")
            Text(status.runnerProblems.isEmpty || !status.engineInstalled
                ? "Connects Windows games to Steam."
                : status.runnerProblems.joined(separator: " "))
        }
    }
}
