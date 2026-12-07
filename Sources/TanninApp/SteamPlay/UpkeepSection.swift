import SwiftUI
import TanninCore

/// "After the Update": what an earlier Tannin installed that this one would bring up to date, one row each.
/// Nothing is downloaded or changed until a row's button is pressed.
struct UpkeepSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Section("Finish Updating") {
            switch model.upkeepProgress {
            case let .working(item):
                LabeledContent {
                    EmptyView()
                } label: {
                    Label {
                        Text(workingTitle(item))
                        Text(workingCaption(item))
                        if let fraction = model.upkeepDownload?.fraction, model.upkeepDownload?.isVerifying == false {
                            ProgressView(value: fraction)
                                .accessibilityLabel("\(item.title) download")
                        }
                    } icon: {
                        ProgressView().controlSize(.small)
                    }
                }
            case .finished:
                LabeledContent {
                    Button("Done") { model.dismissUpkeepResult() }
                } label: {
                    Label {
                        Text("Everything is up to date")
                        if let status = model.status {
                            Text("\(status.stackSummary), Steam bridge \(status.bridgeVersion).")
                        }
                    } icon: {
                        StatusSymbol.ok.image
                    }
                }
            case let .failed(item, message):
                LabeledContent {
                    Button("Show Logs") { model.selection = .logs }
                    Button("Try Again") { Task { await model.runUpkeep(item) } }
                        .disabled(model.isBusy)
                } label: {
                    Label {
                        Text("The update didn’t finish")
                        Text("Nothing changed, and Steam Play still works. \(message)")
                    } icon: {
                        StatusSymbol.warning.image
                    }
                }
            case nil:
                ForEach(model.upkeep) { item in
                    LabeledContent {
                        Button(item.action) { Task { await model.runUpkeep(item) } }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.isBusy)
                    } label: {
                        Label {
                            Text(item.title)
                            Text(detail(item))
                        } icon: {
                            StatusSymbol.download.image
                        }
                    }
                }
            }
        }
    }

    private func detail(_ item: Upkeep.Item) -> String {
        guard item == .steamPlay, model.upkeepDownloadBytes > 0 else { return item.detail }
        return "\(item.detail) \(model.upkeepDownloadBytes.megabytes) to download."
    }

    private func workingTitle(_ item: Upkeep.Item) -> String {
        switch item {
        case .steamPlay: "Updating Steam Play…"
        case .gameProfiles: "Adding game profiles…"
        case .graphicsLayers: "Adding the renderers…"
        }
    }

    private func workingCaption(_ item: Upkeep.Item) -> String {
        switch item {
        case .gameProfiles: return "Registering the compatibility tool with Steam."
        case .graphicsLayers: return "This takes a few seconds."
        case .steamPlay:
            guard let download = model.upkeepDownload else { return "This takes about a minute." }
            if download.isVerifying { return "Verifying the download…" }
            let received = download.received.megabytes
            return "Downloading. " + (download.total.map { "\(received) of \($0.megabytes)" } ?? received) + "."
        }
    }
}
