import SwiftUI
import TanninCore

/// The Wine engines Tannin has tested, as a list: which are installed, which is the default, the games on each,
/// and the button that installs one. Only engines that come with this Tannin are listed.
struct EnginesSection: View {
    @Environment(AppModel.self) private var model
    @State private var review: Review?
    private struct Review: Identifiable {
        let id = UUID()
        let impact: WineImpact
    }

    var body: some View {
        ComponentGroup(title: "Wine versions") {
            ForEach(model.engines) { row in
                if row.id != model.engines.first?.id { Divider() }
                ComponentRow(kind: .engine, title: row.spec.title, installed: row.isInstalled) {
                    caption(row)
                } controls: {
                    control(row)
                }
            }
        }
        .onChange(of: model.previewImpact, initial: true) { _, impact in
            guard model.fixtureActive else { return }
            review = impact.map { Review(impact: $0) }
        }
        .sheet(item: $review) { item in
            WineChangeSheet(impact: item.impact, initiallyExpanded: model.previewExpanded)
        }
    }

    private func request(_ spec: EngineSpec, _ operation: WineImpact.Operation) {
        Task {
            if let impact = await model.reviewWineChange(spec, operation: operation) {
                review = Review(impact: impact)
            }
        }
    }

    private func progress(_ row: EngineRow) -> EngineProgress? {
        model.engineProgress?.spec == row.spec ? model.engineProgress : nil
    }

    /// The engine setup installs is not offered here before setup has: setup builds the Steam bridge around it.
    private var setupHasInstalledAnEngine: Bool { model.status?.engineInstalled == true }

    // MARK: Pieces of a row

    @ViewBuilder private func caption(_ row: EngineRow) -> some View {
        if let progress = progress(row) {
            Text(progress.caption())
            if let fraction = progress.fraction {
                ProgressView(value: fraction)
                    .accessibilityLabel("\(row.spec.title) download")
            }
        } else if row.isInstalled {
            Text(installedCaption(row))
        } else if row.spec == .forSetup, !setupHasInstalledAnEngine {
            Text("Included in setup.")
        } else {
            Text("\(row.spec.downloadSize) to download.")
        }
    }

    private func installedCaption(_ row: EngineRow) -> String {
        var facts = row.isDefault ? ["Default", row.games.count.gamesPhrase] : [row.games.count.gamesPhrase]
        if let size = row.size { facts.append(size.formatted(.byteCount(style: .file))) }
        return facts.joined(separator: " · ")
    }

    @ViewBuilder private func control(_ row: EngineRow) -> some View {
        if let progress = progress(row) {
            if progress.isPaused {
                Button("Resume") { Task { await model.installEngine(row.spec) } }
                    .disabled(model.isBusy)
            } else {
                Button("Pause") { model.pauseDownloads() }
                    .disabled(progress.download?.isVerifying == true)
            }
        } else if !row.isInstalled {
            if row.spec == .forSetup, !setupHasInstalledAnEngine {
                Text("Not installed").foregroundStyle(.secondary)
            } else {
                Button("Install") { Task { await model.installEngine(row.spec) } }
                    .disabled(model.isBusy || !setupHasInstalledAnEngine)
            }
        } else {
            if row.isDefault {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.duskAccent)
                    .accessibilityLabel("Default Wine version")
            } else {
                Button("Make Default…") { request(row.spec, .makeDefault) }
                    .disabled(model.isBusy)
            }
            Menu("More options for \(row.spec.title)", systemImage: "ellipsis.circle") {
                Button("Show in Finder") { model.showEngineInFinder(row.spec) }
                if !row.isDefault {
                    Divider()
                    Button("Remove…") { request(row.spec, .remove) }
                }
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .imageScale(.large)
            .frame(width: 26, height: 26)
            .fixedSize()
            .disabled(model.isBusy)
        }
    }
}
