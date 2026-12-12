import SwiftUI
import TanninCore

/// The five things setup needs, one line each, for anyone who wants to see them.
struct SetupDetails: View {
    @Environment(AppModel.self) private var model
    let phase: SetupPhase

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Setup.Step.allCases) { step in
                if step != Setup.Step.allCases.first { Divider().padding(.horizontal, 12) }
                HStack(spacing: 10) {
                    mark(step)
                        .frame(width: 16)
                    Text(name(step))
                    Spacer(minLength: 12)
                    Text(value(step))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(height: phase == .readyForSteamPlay ? 28 : 33)
                .accessibilityElement(children: .combine)
            }
        }
        .background(.fill.quaternary, in: .rect(cornerRadius: 10))
    }

    private func isDone(_ step: Setup.Step) -> Bool { model.setup[step]?.isDone == true }

    /// What setup is doing to this step right now, if it is the one in hand.
    private func stage(_ step: Setup.Step) -> (stage: SetupWork.Stage, isRunning: Bool)? {
        let found: (SetupWork, Bool)? = switch phase {
        case let .working(work): (work, true)
        case let .paused(work), let .failed(_, work): (work, false)
        default: nil
        }
        guard let (work, isRunning) = found else { return nil }
        let owner: Setup.Step = switch work.stage {
        case .rosetta: .rosetta
        case .engineDownload, .engineUnpack: .engine
        case .bridgePrepare, .bridgeDownload, .bridgeBuild: .bridge
        }
        return owner == step ? (work.stage, isRunning) : nil
    }

    @ViewBuilder private func mark(_ step: Setup.Step) -> some View {
        if step == .steamPlay, needsAttention {
            StatusSymbol.warning.image
        } else if step == .steamPlay, phase == .addingSteamPlay {
            ProgressView().controlSize(.small)
        } else if isDone(step) {
            StatusSymbol.ok.image
        } else if stage(step)?.isRunning == true {
            ProgressView().controlSize(.small)
        } else {
            StatusSymbol.pending.image
        }
    }

    private var needsAttention: Bool {
        switch phase {
        case .registrationFailed, .reopenFailed, .steamPlayFailed, .steamPlayRefused, .foreignTool: true
        default: false
        }
    }

    private func name(_ step: Setup.Step) -> String {
        switch step {
        case .rosetta: "Rosetta"
        case .steam: "Steam"
        case .engine: "Wine"
        case .bridge: "Steam bridge"
        case .steamPlay: "Steam Play"
        }
    }

    private func value(_ step: Setup.Step) -> String {
        if let (stage, isRunning) = stage(step), !isDone(step) {
            guard isRunning else { return phase.isPaused ? "Paused" : "Stopped" }
            return switch stage {
            case .rosetta: "Installing"
            case .engineDownload, .bridgeDownload, .bridgePrepare: "Downloading"
            case .engineUnpack: "Unpacking"
            case .bridgeBuild: "Building"
            }
        }
        switch step {
        case .rosetta:
            return isDone(step) ? "Installed" : "Not installed"
        case .steam:
            guard isDone(step) else { return "Not installed" }
            return "In Applications" + (model.status?.steamBuild.map { ", build \($0)" } ?? "")
        case .engine:
            return isDone(step) ? "Version \(model.status?.engineWine ?? EngineSpec.forSetup.wine)" : toDownload(step)
        case .bridge:
            if isDone(step) { return "Installed" }
            // While the engine is on its way the bridge is simply next.
            return stage(.engine) != nil ? "Waiting for Wine" : toDownload(step)
        case .steamPlay:
            switch phase {
            case .registrationFailed: return "Register game profiles"
            case .reopenFailed: return "Open Steam"
            case .foreignTool: return "Another tool has modified Steam"
            case .readyForSteamPlay: return "Ready to enable"
            case .steamPlayRefused: return "Permission needed"
            case .steamPlayFailed: return "Try again"
            case .addingSteamPlay: return "Finishing setup"
            default: return isDone(step) ? "Installed" : "Asks first"
            }
        }
    }

    private func toDownload(_ step: Setup.Step) -> String {
        let bytes = model.setupDownloadBytes[step] ?? Setup.downloads(for: step).reduce(Int64(0)) { $0 + ($1.size ?? 0) }
        return bytes > 0 ? "\(bytes.megabytes) to download" : "Downloaded"
    }
}
