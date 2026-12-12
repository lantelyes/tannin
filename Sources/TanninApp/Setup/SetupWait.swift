import SwiftUI
import TanninCore

/// Display progress for the current transfer, using the same bytes in the bar and label.
struct SetupWait: View {
    enum State: Equatable {
        case working, paused
        case failed(String)
    }

    let work: SetupWork
    let state: State

    var body: some View {
        VStack(spacing: 8) {
            bar
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                if case .failed = state {
                    StatusSymbol.warning.image
                }
                Text(line)
                    .foregroundStyle(isFailed ? .primary : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: amount == nil ? nil : .infinity, alignment: .leading)
                if let amount {
                    Text(amount)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .frame(width: 460)
        .accessibilityElement(children: .combine)
    }

    private var isFailed: Bool {
        if case .failed = state { return true }
        return false
    }

    @ViewBuilder private var bar: some View {
        if let fraction = work.downloadFraction, state == .working || work.hasRetainedBytes {
            ProgressView(value: fraction)
                .accessibilityLabel(progressLabel)
        } else if state == .working {
            ProgressView()
                .progressViewStyle(.linear)
                .accessibilityLabel(progressLabel)
        }
    }

    private var progressLabel: String {
        guard let step = work.downloadStep else { return line }
        return "\(step == 1 ? "Wine" : "Steam bridge"), download \(step) of 2"
    }

    private var line: String {
        switch state {
        case let .failed(message): message
        case .paused: work.downloadStep == 1 ? "Wine download paused" : "Steam bridge download paused"
        case .working:
            switch work.stage {
            case .rosetta: "Installing Rosetta…"
            case .engineDownload: "Wine \(EngineSpec.forSetup.wine)"
            case .engineUnpack: "Verifying and unpacking Wine \(EngineSpec.forSetup.wine)…"
            case .bridgePrepare: "Preparing the Steam bridge…"
            case .bridgeDownload: "Steam bridge"
            case .bridgeBuild: "Building the Steam bridge…"
            }
        }
    }

    private var amount: String? {
        guard let received = work.received, state == .working || work.hasRetainedBytes else { return nil }
        return work.total.map { "\(received.megabytes) of \($0.megabytes)" } ?? received.megabytes
    }
}
