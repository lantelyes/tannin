import AppKit
import SwiftUI
import TanninCore

/// The Steam add-on's log, newest first. Raw lines stay in this view. Reports have a separate preview.
struct LogsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Updates.self) private var updates
    @State private var filter = LogFilter.all
    @State private var search = ""
    @State private var selection: LogLine.ID?
    @State private var failedToCopy = false
    @State private var copiedID: LogLine.ID?

    private var lines: [LogLine] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.logLines.reversed().filter { line in
            filter.includes(line) && (query.isEmpty || line.message.localizedStandardContains(query)
                || line.source.localizedStandardContains(query))
        }
    }

    var body: some View {
        @Bindable var model = model
        let lines = lines
        let selected = lines.first { $0.id == selection }
        Group {
            if lines.isEmpty {
                ContentUnavailableView {
                    Label(model.logLines.isEmpty ? "No Logs Yet" : "No Matching Lines", systemImage: "doc.text")
                } description: {
                    Text(model.logLines.isEmpty
                        ? "Logs appear after Steam starts with Steam Play on."
                        : "Try another search or clear your filters.")
                } actions: {
                    if !model.logLines.isEmpty {
                        Button("Clear Filters") {
                            search = ""
                            filter = .all
                        }
                    }
                }
            } else {
                table(lines, selected: selected)
            }
        }
        // IDs count from the start of the most recent 400 lines. Never silently select a new line
        // when the log rolls forward or a filter hides the existing selection.
        .onChange(of: lines) { previous, current in
            copiedID = nil
            guard let selection else { return }
            if previous.first(where: { $0.id == selection }) != current.first(where: { $0.id == selection }) {
                self.selection = nil
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer(count: lines.count, selected: selected) }
        .safeAreaInset(edge: .top, spacing: 12) {
            HStack(spacing: 14) {
                Picker("Show", selection: $filter) {
                    ForEach(LogFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .tint(Color.duskControl)
                .labelsHidden()
                .fixedSize()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Search logs", text: $search)
                        .textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button("Clear Search", systemImage: "xmark.circle.fill") { search = "" }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(.quaternary.opacity(0.54), in: .capsule)
            }
            .padding(.top, 9)
        }
        .alert("Couldn’t copy the selection", isPresented: $failedToCopy) { Button("OK") {} }
        .sheet(isPresented: $model.isReviewingReport, onDismiss: { model.reportGameID = nil }) {
            if let status = model.status {
                ReportPreview(report: snapshot(status, visible: lines, selected: selected),
                              gameID: model.reportGameID)
            }
        }
    }

    private func table(_ lines: [LogLine], selected: LogLine?) -> some View {
        Table(lines, selection: $selection) {
            TableColumn("Time") { line in
                Text(line.time).monospacedDigit()
            }
            .width(min: 60, ideal: 66, max: 70)
            TableColumn("Source") { line in
                Text(line.source)
            }
            .width(min: 70, ideal: 95, max: 100)
            TableColumn("Message") { line in
                HStack(spacing: 5) {
                    if line.level == .warning { StatusSymbol.warning.image }
                    if line.level == .error {
                        Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                    }
                    Text(line.message).lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(line.text)
            }
        }
        .alternatingRowBackgrounds()
        .onCopyCommand(perform: selected.map { line in
            { [NSItemProvider(object: line.text as NSString)] }
        })
    }

    private func footer(count: Int, selected: LogLine?) -> some View {
        VStack(spacing: 0) {
            Divider()
            if let selected {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(selected.level.rawValue.capitalized) · \(selected.time) · \(selected.source)")
                            .font(.callout).foregroundStyle(.secondary)
                        ScrollView {
                            Text(selected.message)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 96)
                        .scrollBounceBehavior(.basedOnSize)
                    }
                    Button(copiedID == selected.id ? "Copied" : "Copy Selection") {
                        failedToCopy = !LogClipboard.copy(selected.text)
                        copiedID = failedToCopy ? nil : selected.id
                    }
                    .task(id: copiedID) {
                        guard copiedID != nil else { return }
                        try? await Task.sleep(for: .seconds(2))
                        if !Task.isCancelled { copiedID = nil }
                    }
                    .help("Copy the selected log line (⌘C)")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                Divider()
            }
            HStack {
                Text("\(count) shown")
                    .help("Tannin keeps the last 400 log lines.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([model.logFile])
                }
                .disabled(model.logLines.isEmpty)
                Button("Review Report…") {
                    model.reportGameID = nil
                    model.isReviewingReport = true
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.duskControl)
                .disabled(model.status == nil)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }

    private func snapshot(_ status: TanninStatus, visible: [LogLine], selected: LogLine?) -> SteamPlayReport {
        let games = model.library.installed.filter { $0.install == .installed }.map { game in
            SteamPlayReport.Game(id: game.appID, name: game.name, wine: model.engine(for: game.appID).wine,
                                 renderer: game.settings.layer, readiness: model.profileReadiness[game.appID],
                                 wantsVulkan: model.requestsVulkan(game), fixedWindow: model.fixedWindows[game.appID])
        }
        return SteamPlayReport(version: updates.currentVersion, status: status, games: games, visible: visible, selected: selected)
    }
}

@MainActor
enum LogClipboard {
    static func copy(_ text: String) -> Bool {
        guard Snapshotter.outputFolder == nil else { return false }
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setString(text, forType: .string) else { return false }
        AccessibilityNotification.Announcement("Copied").post()
        return true
    }
}
