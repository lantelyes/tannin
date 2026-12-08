import SwiftUI
import TanninCore

struct GameProfileControl: View {
    @Environment(AppModel.self) private var model
    let id: String
    let readiness: ProfileReadiness

    var body: some View {
        if model.profileSetupID == id {
            if model.profileStage == .installing, let download = model.profileDownload, !download.isVerifying {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(download.total.map { "\(download.received.megabytes) of \($0.megabytes)" } ?? download.received.megabytes)
                        .font(.caption).foregroundStyle(.secondary)
                    ProgressView(value: download.fraction ?? 0).frame(width: 144)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        } else {
            switch readiness {
            case .off, .ready:
                Picker("Profile", selection: Binding(get: { readiness == .ready }, set: { model.chooseProfile($0, for: id) })) {
                    Text("Optimized").tag(true)
                    Text("Default").tag(false)
                }
                .fixedSize().disabled(model.isBusy)
            case let .blocked(message):
                VStack(alignment: .trailing, spacing: 3) {
                    Menu("Profile") {
                        Button("Open Steam Play") { model.selection = .steamPlay }
                        optOut
                    }.fixedSize()
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            default:
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Profile").foregroundStyle(.secondary)
                        Menu {
                            optOut
                        } label: {
                            Text(action)
                        } primaryAction: {
                            Task { await model.setUpProfile(id) }
                        }
                        .menuStyle(.button)
                        .buttonStyle(.borderedProminent)
                        .accessibilityHint(caption ?? "")
                        .fixedSize().disabled(model.isBusy)
                    }
                    if let caption { Text(caption).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private var optOut: some View {
        Button("Use Default") { model.chooseProfile(false, for: id) }
            .disabled(model.isBusy || readiness == .recover || readiness == .reopen)
    }
    private var action: String {
        switch readiness {
        case .reopen: return "Open Steam"
        case .recover: return "Resume Setup"
        case let .install(spec, _): return model.profileRetry.contains(id) ? "Resume Setup" : "Install \(spec.title)"
        case let .use(spec): return "Use \(spec.title)"
        default: return "Apply Profile"
        }
    }

    private var caption: String? {
        let restart = model.status?.steamRunning == true
        if case let .install(_, bytes) = readiness, bytes > 0 {
            return restart ? "Steam restarts after the \(bytes.megabytes) download." : "\(bytes.megabytes) download"
        }
        if case let .use(spec) = readiness, let pin = model.gameEngines[id]?.pin, pin != spec {
            return restart ? "Switches from \(pin.title) and restarts Steam." : "Switches from \(pin.title)."
        }
        return restart && readiness != .reopen ? "Restarts Steam" : nil
    }
}
