import SwiftUI
import TanninCore

/// Keep the preview stable while Steam writes new lines. Only an explicit scope change rebuilds it.
struct ReportPreview: View {
    @Environment(\.dismiss) private var dismiss
    @State private var report: SteamPlayReport
    @State private var scope: SteamPlayReport.Scope
    @State private var review: SteamPlayReport.Review?
    @State private var failed = false

    init(report: SteamPlayReport, gameID: String? = nil) {
        _report = State(initialValue: report)
        // A direct game-page review must never silently select another game.
        let wanted = gameID ?? report.suggestedGame
        let installed = report.games.first { $0.id == wanted }
        _scope = State(initialValue: SteamPlayReport.Scope(gameID: installed?.id))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Review Report").font(.title2.bold())
            if !report.games.isEmpty {
                Picker("Game", selection: Binding(
                    get: { scope.gameID },
                    set: { scope = SteamPlayReport.Scope(gameID: $0) }
                )) {
                    Text("Steam Play Only").tag(String?.none)
                    Divider()
                    ForEach(report.games) { game in
                        Text(game.name).tag(Optional(game.id))
                    }
                }
                if report.games.count > 1 || scope.gameID == nil {
                    Toggle("Include other installed games", isOn: $scope.library)
                }
            }
            Text("Includes system details and up to 60 matching log lines from your selection or filters. Unrecognized messages are hidden.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            GroupBox {
                if let review, review.scope == scope {
                    ReviewScrollArea(limit: 380, reservedHeight: 265) {
                        Text(verbatim: review.text)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                    }
                    .id(scope)
                } else {
                    ProgressView("Preparing report…")
                        .frame(maxWidth: .infinity, minHeight: 96)
                }
            }
            if failed {
                Label("Couldn’t copy the report. Try again.", systemImage: "exclamationmark.triangle")
            }
            HStack {
                Text("Only this text will be copied. Nothing is sent.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Copy Report") {
                    guard let review, review.scope == scope else { return }
                    if review.copy(for: scope, using: { LogClipboard.copy($0) }) {
                        dismiss()
                    } else {
                        failed = true
                    }
                }
                .disabled(review?.scope != scope)
                .keyboardShortcut(.defaultAction)
                .tint(Color.duskControl)
            }
        }
        .padding(20)
        .frame(width: 530)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: scope) {
            failed = false
            review = nil
            let requested = scope
            let snapshot = report
            let paths: Paths? = Snapshotter.outputFolder == nil ? .app : nil
            let result = await Task.detached {
                snapshot.review(requested, paths: paths)
            }.value
            guard !Task.isCancelled, scope == requested else { return }
            review = result
        }
    }
}
