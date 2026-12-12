import SwiftUI
import TanninCore

/// The middle of the setup window: the one thing to do next, or what is happening now.
struct SetupAction: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let phase: SetupPhase
    @Binding var isAddingSteamPlay: Bool
    /// What the last screen's button does.
    let finish: () -> Void

    private static let steamPage = URL(string: "https://store.steampowered.com/about/")!

    var body: some View {
        VStack(spacing: 13) {
            switch phase {
            case .checking:
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Checking Steam")

            case .steamMissing:
                SetupNotice(title: "Steam isn’t in your Applications folder", detail: "Install Steam and sign in, then return to Tannin.") {
                    Button("Get Steam") { openURL(Self.steamPage) }
                }

            case let .before(needsRosetta, bytesLeft, fraction):
                start(fraction > 0 ? "Continue Setup" : "Set Up Tannin")
                Text(startCaption(needsRosetta: needsRosetta, bytesLeft: bytesLeft, isContinuing: fraction > 0))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 495)

            case let .working(work):
                SetupWait(work: work, state: .working)
                if work.canPause {
                    Button("Pause") { model.pauseDownloads() }
                        .controlSize(.large)
                }

            case let .paused(work):
                SetupWait(work: work, state: .paused)
                Button("Resume", action: run)
                    .buttonStyle(.borderedProminent)
                    .tint(Color.duskControl)
                    .controlSize(.large)
                    .disabled(model.isBusy)

            case let .failed(message, work):
                SetupWait(work: work, state: .failed(message))
                Button(work.hasRetainedBytes ? "Resume" : "Try Again", action: run)
                    .buttonStyle(.borderedProminent)
                    .tint(Color.duskControl)
                    .controlSize(.large)
                    .disabled(model.isBusy)

            case .readyForSteamPlay:
                SteamPlayCard()
                    .frame(width: 530)
                Button("Enable & Restart Steam") {
                    Task { await model.addSteamPlayFromSetup() }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.duskControl)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(model.isBusy)

            case .foreignTool:
                if case .foreign(let path) = model.status?.steamPlay,
                   let first = path.split(separator: ":").first {
                    Text("Detected file · \(URL(fileURLWithPath: String(first)).lastPathComponent)")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                ForeignSteamActions()

            case .addingSteamPlay:
                ProgressView().controlSize(.small)

            case .steamPlayRefused:
                Button("Review Changes…") { isAddingSteamPlay = true }
                SteamPermissionActions {
                    Task { await model.addSteamPlayFromSetup() }
                }

            case .steamPlayFailed, .registrationFailed, .reopenFailed:
                Button(retryTitle) { Task { await model.addSteamPlayFromSetup() } }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.duskControl)
                    .controlSize(.large)
                    .disabled(model.isBusy)

            case .done:
                if model.setupDestination == .scanning {
                    ProgressView().controlSize(.small)
                } else {
                    Button(model.setupDestination == .empty ? "Done" : "Show My Games", action: finish)
                        .buttonStyle(.borderedProminent)
                        .tint(Color.duskControl)
                        .controlSize(.extraLarge)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    private func start(_ label: String) -> some View {
        Button(label, action: run)
            .buttonStyle(.borderedProminent)
            .tint(Color.duskControl)
            .controlSize(.extraLarge)
            .keyboardShortcut(.defaultAction)
            .disabled(model.isBusy)
    }

    private var retryTitle: String {
        switch phase {
        case .registrationFailed: "Finish Setup"
        case .reopenFailed: "Open Steam"
        default: "Try Again"
        }
    }

    private func startCaption(needsRosetta: Bool, bytesLeft: Int64, isContinuing: Bool) -> String {
        let amount = bytesLeft == 0 ? "Downloads complete" :
            isContinuing ? "\(bytesLeft.megabytes) left to download" : "\(bytesLeft.megabytes) to download"
        let caption = isContinuing ? amount : "\(amount) · 2 GB of space before games"
        guard needsRosetta else { return caption }
        return "\(caption)\nSetup installs Rosetta, Apple’s translator for Intel code. By continuing, you accept Apple’s license for Rosetta."
    }

    private func run() {
        Task { await model.runSetup() }
    }
}
