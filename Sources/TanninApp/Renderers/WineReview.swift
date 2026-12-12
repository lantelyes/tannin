import SwiftUI
import TanninCore

enum WineReview {
    static func moveMessage(game: String, hasEnvironment: Bool, changesVersion: Bool,
                            backup: EnvironmentCopy.Info?, steamOpen: Bool) -> String {
        var message = "Other games won’t change."
        if changesVersion, hasEnvironment {
            if let backup {
                message = "This replaces the \(backup.made.formatted(date: .abbreviated, time: .shortened)) backup of \(game) with a new copy of its Windows environment."
            } else {
                message = "Tannin will back up the game’s Windows environment, including settings and any saves stored there."
            }
        }
        return message + (steamOpen ? " Steam will restart." : "")
    }

    static func restoreMessage(game: String, backup: EnvironmentCopy.Info, steamOpen: Bool) -> String {
        "Restore \(game) to Wine \(backup.fromWine) using the backup from \(backup.made.formatted(date: .abbreviated, time: .shortened))? The current Windows environment will move to the Trash. Newer local saves there won’t appear in the game. Tannin won’t change Steam Cloud saves." + (steamOpen ? " Steam will restart." : "")
    }
}

struct WineChangeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let impact: WineImpact
    @State private var expanded: Bool

    init(impact: WineImpact, initiallyExpanded: Bool = false) {
        self.impact = impact
        _expanded = State(initialValue: initiallyExpanded)
    }

    private var removing: Bool { impact.operation == .remove }
    private var blocked: Bool { !impact.blocked.isEmpty }
    private var destination: String { removing ? impact.fallback.title : impact.version.title }

    var body: some View {
        let moving = impact.moving
        let others = impact.staying
        let needsCopies = moving.contains(where: \.hasEnvironment)
        let replacing = impact.replacesBackup
        VStack(alignment: .leading, spacing: 12) {
            Text(removing ? "Remove \(impact.version.title)?" : "Make \(destination) the default?")
                .font(.title3.bold())
            if blocked {
                Text("These profiles require \(impact.version.title). Turn off the game profile for each game before removing this version.")
            } else {
                if !moving.isEmpty {
                    Text("\(moving.count.gamesPhrase) will switch to \(destination).")
                }
                if needsCopies {
                    Text(replacing ? "Tannin will replace the backups listed below with fresh copies of the games’ Windows environments." :
                            "Tannin will back up existing Windows environments first.")
                }
                if removing { Text("\(impact.version.title) will move to the Trash.") }
                if impact.needsSteamClosed, model.status?.steamRunning == true { Text("Steam will restart.") }
            }
            if blocked || !moving.isEmpty || !others.isEmpty {
                ReviewScrollArea(limit: 310, reservedHeight: 245) {
                    VStack(alignment: .leading, spacing: 8) {
                        if blocked {
                            entries(impact.blocked)
                        } else {
                            entries(moving)
                            if !others.isEmpty {
                                DisclosureGroup("Staying on their current version (\(others.count))", isExpanded: $expanded) {
                                    entries(others)
                                }
                            }
                        }
                    }
                    .padding(10)
                }
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            }
            HStack {
                Spacer()
                Button(blocked ? "Close" : "Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if !blocked {
                    Button(removing ? "Remove \(impact.version.title)" : replacing ? "Replace Backups and Make Default" : "Make Default",
                           role: removing || replacing ? .destructive : nil) {
                        guard !model.fixtureActive else { return }
                        dismiss()
                        Task { await model.applyWineChange(impact) }
                    }
                    .disabled(model.isBusy)
                }
            }
        }
        .padding(20)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func entries(_ entries: [WineImpact.Entry]) -> some View {
        ForEach(entries) { entry in
            let game = model.library.game(entry.id)
            VStack(alignment: .leading, spacing: 2) {
                Text(game?.name ?? "Steam app \(entry.id)").fontWeight(.medium)
                    .fixedSize(horizontal: false, vertical: true)
                Text(caption(entry, game: game)).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func caption(_ entry: WineImpact.Entry, game: LibraryGame?) -> String {
        var labels = [entry.wine.title]
        let assignment = switch entry.assignment {
        case .followsDefault: "Default"
        case .pinned: "Game setting"
        case .profile: "Required by profile"
        }
        labels.append(assignment)
        if game?.isInstalled == false { labels.append("Not installed") }
        if !blocked, entry.hasEnvironment, let backup = entry.backup,
           removing ? entry.wine == impact.version : entry.assignment == .followsDefault {
            labels.append("Replaces backup from \(backup.made.formatted(date: .abbreviated, time: .shortened))")
        }
        return labels.joined(separator: " · ")
    }
}
