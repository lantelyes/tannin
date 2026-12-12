import SwiftUI
import TanninCore

struct GameHeroDetails: View {
    @Environment(AppModel.self) private var model
    let game: LibraryGame

    var body: some View {
        HStack(spacing: 9) {
            if model.profileSetupID == game.id {
                Text(model.profileSubtitle(game.id) ?? "Setting up…")
                if let d = model.profileDownload, !d.isVerifying, model.profileStage == .installing {
                    ProgressView(value: d.fraction).frame(width: 104).tint(.white)
                    Text(d.received.megabytes + (d.total.map { " of " + $0.megabytes } ?? "")).monospacedDigit()
                }
            } else {
                switch model.action(for: game) {
                case .play:
                    if game.minutesPlayed > 0 {
                        Label(game.minutesPlayed >= 60 ? "\(game.minutesPlayed / 60) hr played" :
                                "\(game.minutesPlayed) min played", systemImage: "clock")
                    } else { Text("Ready to play") }
                    if let size = game.sizeOnDisk, size > 0 {
                        Text("·")
                        Text(size.formatted(.byteCount(style: .file)))
                    }
                    if model.profileReadiness[game.id] == .ready {
                        Text("·")
                        Label("Game profile", systemImage: "wand.and.stars")
                    }
                case .setup: Text(setupText)
                case .retry: Text(model.profileFailure(game.id) ?? "Launch unconfirmed. Check Steam for a sign-in window.")
                case .blocked: Text(model.problem?.title ?? "Steam Play needs attention")
                case .install: Text("In your Steam library")
                default: Text(model.action(for: game).status)
                }
            }
        }
        .font(.system(size: 14, weight: .medium))
        .lineLimit(2)
        .foregroundStyle(.white)
        .shadow(color: .black, radius: 3)
        .accessibilityElement(children: .combine)
    }

    private var setupText: String {
        let restart = model.status?.steamRunning == true ? " · Steam will restart" : ""
        switch model.profileReadiness[game.id] {
        case .install(let spec, let bytes):
            return "\(spec.title) for this game" + (bytes > 0 ? " · \(bytes.megabytes)" : "") + restart
        case .use(let spec): return "\(spec.title) for this game" + restart
        case .apply: return "Finish setting up this game" + restart
        case .update: return "Game profile update available"
        case .recover: return "Setup was interrupted" + restart
        case .reopen: return "Reopen Steam to finish setup"
        case .blocked(let text): return text
        default: return "Game setup"
        }
    }
}

struct GameMainButton: View {
    @Environment(AppModel.self) private var model
    let game: LibraryGame
    private var action: GameAction { model.action(for: game) }
    private var busyHere: Bool { model.profileSetupID == game.id }
    private var canStop: Bool {
        busyHere && (model.profileStage == .waitingForGame ||
                     model.profileStage == .installing && model.profileDownload?.isVerifying == false)
    }

    var body: some View {
        let label = title
        Button(action: perform) {
            if !canStop && (busyHere || action == .starting || action == .checking) {
                HStack { ProgressView().controlSize(.small); Text(label.0) }
            } else { Label(label.0, systemImage: label.1) }
        }
        .buttonStyle(HeroButtonStyle(primary: true))
        .disabled(!canStop && (model.isBusy || busyHere || action == .checking || action == .starting))
        .keyboardShortcut(.return, modifiers: [])
    }

    private var title: (String, String) {
        if canStop {
            return model.profileStage == .waitingForGame ? ("Cancel", "xmark") : ("Pause", "pause.fill")
        }
        if busyHere { return ("Setting Up…", "") }
        switch action {
        case .play: return ("Play", "play.fill")
        case .install: return ("Install in Steam", "arrow.down.circle")
        case .installing: return ("View Downloads", "arrow.down.circle")
        case .running: return ("Show in Steam", "arrow.up.right")
        case .openSteam: return ("Open Steam", "arrow.up.right")
        case .checking: return ("Checking…", "")
        case .starting: return ("Starting…", "")
        case .blocked: return ("Open Steam Play", "gearshape")
        case .saveAndPlay: return ("Review Changes", "slider.horizontal.3")
        case .retry: return ("Try Again", "arrow.clockwise")
        case .setup:
            switch model.profileReadiness[game.id] {
            case .update: return ("Update Profile", "arrow.triangle.2.circlepath")
            case .recover: return ("Resume Setup", "arrow.clockwise")
            case .reopen: return ("Open Steam", "arrow.up.right")
            case .blocked: return ("Review Setup", "wrench")
            case .use(let spec): return ("Use \(spec.title)", "shippingbox")
            case .apply: return ("Apply Profile", "wand.and.stars")
            default: return (model.profileIssues[game.id] == .download ? "Resume Download" : "Set Up Game", "arrow.down.circle")
            }
        }
    }

    private func perform() {
        if canStop { model.pauseDownloads(); return }
        guard let latest = model.library.game(game.id), !model.isBusy else { return }
        switch model.action(for: latest) {
        case .checking, .starting: return
        case .install: model.install(latest)
        case .installing: model.showDownloads()
        case .running: model.showInSteam(latest)
        case .blocked: model.selection = .steamPlay
        case .saveAndPlay: model.gamePanel = .settings(game.id)
        case .openSteam: model.openSteam()
        case .play, .retry: model.play(latest)
        case .setup:
            // Review any backup replacement or changed settings before committing a setup.
            if model.edits(latest).changed { model.gamePanel = .settings(game.id); return }
            if case .install = model.profileReadiness[game.id], model.environmentCopies[game.id] == nil {
                Task { await model.setUpProfile(latest.id) }
            } else {
                model.reviewProfile(for: game)
            }
        }
    }
}
