import SwiftUI
import TanninCore

extension ProfileReadiness {
    var needsSetup: Bool {
        switch self {
        case .ready, .off: false
        default: true
        }
    }
}

/// The temporary section at the top of an installed game's settings.
struct GameProfileSetupCard: View {
    @Environment(AppModel.self) private var model
    let id: String
    let readiness: ProfileReadiness

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "arrow.down")
                .font(.headline)
                .foregroundStyle(.tint)
                .frame(width: 30, height: 30)
                .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 7))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                if model.profileSetupID == id {
                    progress
                } else {
                    prompt
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .contain)
    }

    private var restart: String? {
        model.status?.steamRunning == true ? "Restarts Steam" : nil
    }

    private func caption(_ detail: String?) -> String? {
        let parts = [detail, restart].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder private var prompt: some View {
        switch readiness {
        case let .install(spec, bytes):
            let retry = model.profileIssues[id] == .download
            let detail = bytes > 0 ? (restart == nil ? "\(bytes.megabytes) download" : bytes.megabytes) : nil
            action(retry ? "Download interrupted" : "This game needs \(spec.title)",
                   detail: caption(detail), button: retry ? "Retry Download" : "Install Wine")
        case let .use(spec):
            let pin = model.gameEngines[id]?.pin
            action("This game needs \(spec.title)", detail: caption(pin.map { "Switches from \($0.title)" }), button: "Use \(spec.title)")
        case .apply:
            action("The game profile needs to be applied", detail: restart, button: "Apply Profile")
        case .update:
            action("Profile update available", detail: restart, button: "Update Profile")
        case .recover:
            action("Game setup was interrupted", detail: restart, button: "Resume Setup")
        case .reopen:
            action("Reopen Steam to finish setup", detail: nil, button: "Open Steam")
        case let .blocked(message):
            Text(message).font(.headline)
            Button("Open Steam Play") { model.selection = .steamPlay }
                .disabled(model.isBusy)
        case .ready, .off:
            EmptyView()
        }
    }

    private func action(_ title: String, detail: String?, button: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            if let detail {
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Button(button) { Task { await model.setUpProfile(id) } }
                .buttonStyle(.borderedProminent)
                .disabled(model.isBusy)
                .padding(.top, 3)
        }
    }

    @ViewBuilder private var progress: some View {
        if model.profileStage == .installing, let download = model.profileDownload, !download.isVerifying {
            Text("Downloading Wine").font(.headline)
            let amount = download.total.map { "\(download.received.megabytes) of \($0.megabytes)" } ?? download.received.megabytes
            Text(amount).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            ProgressView(value: download.fraction)
                .frame(maxWidth: 190)
                .accessibilityLabel("Wine download")
                .accessibilityValue(amount)
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text(model.profileSubtitle(id) ?? "Setting up").font(.headline)
            }
        }
    }
}
