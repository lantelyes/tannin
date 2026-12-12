import SwiftUI
import TanninCore

/// The latest result and outstanding work are independent. Finishing one task
/// must not hide the next task discovered when the plan is refreshed.
struct UpkeepSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section("Steam Play Updates") {
            switch model.upkeepProgress {
            case let .working(item):
                LabeledContent {
                    if model.upkeepTransfer.download?.fraction == nil || model.upkeepTransfer.download?.isVerifying == true {
                        ProgressView().controlSize(.small)
                            .accessibilityLabel(workingCaption(item))
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(workingTitle(item))
                        Text(workingCaption(item)).foregroundStyle(.secondary)
                        let transfer = model.upkeepTransfer
                        if let file = transfer.download, !file.isVerifying {
                            Text(file.total.map { "\(file.received.megabytes) of \($0.megabytes)" } ?? file.received.megabytes)
                                .monospacedDigit()
                            if let fraction = file.fraction {
                                ProgressView(value: fraction)
                                    .accessibilityLabel(workingCaption(item))
                            }
                        }
                        if let total = transfer.plan?.remaining, total > 0 {
                            Text("\(total.megabytes) total for this update.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            case .finished:
                completed("Update complete")
            case let .completed(item):
                completed(completedTitle(item))
            case let .permissionDenied(item):
                VStack(alignment: .leading, spacing: 8) {
                    Text("Allow Tannin to update Steam").fontWeight(.medium)
                    Text("Turn on Tannin in System Settings → Privacy & Security → App Management.")
                    if model.upkeep.first == item {
                        SteamPermissionActions { reviewOrRun(item) }
                    } else {
                        Button("Check Steam Play") { Task { await model.checkUpkeep() } }
                            .disabled(model.isBusy)
                    }
                }
            case let .failed(item, message):
                VStack(alignment: .leading, spacing: 8) {
                    Label("The update didn’t finish", systemImage: "exclamationmark.triangle")
                        .fontWeight(.medium)
                    Text(message)
                    HStack {
                        Button("Open Diagnostics") { model.selection = .logs }
                        Button("Check Steam Play") { Task { await model.checkUpkeep() } }
                        if model.upkeep.first == item {
                            Button("Try Again") { reviewOrRun(item) }
                                .buttonStyle(.borderedProminent)
                                .tint(Color.duskControl)
                        }
                    }
                    .disabled(model.isBusy)
                }
            case nil:
                EmptyView()
            }
            ForEach(model.upkeep) { item in
                if item != activeItem {
                    LabeledContent {
                        Button(buttonTitle(item)) { reviewOrRun(item) }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.duskControl)
                            .disabled(model.isBusy || model.upkeep.first != item)
                    } label: {
                        Label {
                            Text(title(item))
                            Text(detail(item))
                        } icon: {
                            switch item {
                            case .gameProfiles: Image(systemName: "checklist")
                            case .graphicsLayers: Image(systemName: "display")
                            case .steamPlay:
                                if model.upkeepDownloadBytes > 0 {
                                    StatusSymbol.download.image
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func reviewOrRun(_ item: Upkeep.Item) {
        if item == .gameProfiles {
            model.showRegistrationReview = true
        } else {
            Task { await model.runUpkeep(item) }
        }
    }

    private var activeItem: Upkeep.Item? {
        switch model.upkeepProgress {
        case .working(let item), .failed(let item, _), .permissionDenied(let item): item
        default: nil
        }
    }

    private func completed(_ message: String) -> some View {
        LabeledContent {
            if model.upkeep.isEmpty {
                Button("Done") { model.dismissUpkeepResult() }
            }
        } label: {
            Label {
                Text(message)
                if !model.upkeep.isEmpty {
                    Text("^[\(model.upkeep.count) update](inflect: true) remaining")
                }
            } icon: {
                StatusSymbol.ok.image
            }
        }
    }

    private func title(_ item: Upkeep.Item) -> String {
        switch item {
        case .steamPlay: "Steam Play update available"
        case .gameProfiles: "Register game profiles with Steam"
        case .graphicsLayers: "Graphics renderers"
        }
    }

    private func buttonTitle(_ item: Upkeep.Item) -> String {
        switch item {
        case .steamPlay: "Update Steam Play"
        case .gameProfiles: "Review…"
        case .graphicsLayers: "Add Renderers"
        }
    }

    private func completedTitle(_ item: Upkeep.Item) -> String {
        switch item {
        case .steamPlay: "Steam Play updated"
        case .gameProfiles: "Game profiles registered"
        case .graphicsLayers: "Renderers added"
        }
    }

    private func detail(_ item: Upkeep.Item) -> String {
        if let first = model.upkeep.first, first != item {
            switch first {
            case .steamPlay: return "Update Steam Play first."
            case .graphicsLayers: return "Add the graphics renderers first."
            case .gameProfiles: return "Register game profiles first."
            }
        }
        let running = model.status?.steamRunning == true
        switch item {
        case .steamPlay:
            var parts = ["Updates Wine and the Steam bridge."]
            if model.upkeepDownloadBytes > 0 { parts.append("\(model.upkeepDownloadBytes.megabytes) left to download.") }
            if running { parts.append("Steam will quit.") }
            if model.status?.steamPlay == .on { parts.append("macOS may ask for access again.") }
            return parts.joined(separator: " ")
        case .gameProfiles:
            return running ? "Steam will restart." : "Makes compatibility profiles available in Steam."
        case .graphicsLayers:
            return "Adds renderer options. Steam can stay open."
        }
    }

    private func workingTitle(_ item: Upkeep.Item) -> String {
        switch item {
        case .steamPlay: "Updating Steam Play…"
        case .gameProfiles: "Registering game profiles…"
        case .graphicsLayers: "Adding renderers…"
        }
    }

    private func workingCaption(_ item: Upkeep.Item) -> String {
        switch item {
        case .gameProfiles: return "Updating Steam’s compatibility tools."
        case .graphicsLayers: return "Steam can stay open."
        case .steamPlay:
            let transfer = model.upkeepTransfer
            if transfer.isInstalling { return "Installing the update…" }
            guard let download = transfer.download, let plan = transfer.plan else { return "Preparing the update…" }
            return plan.caption(for: download)
        }
    }
}
