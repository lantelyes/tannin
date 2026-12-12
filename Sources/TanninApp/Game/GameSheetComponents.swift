import SwiftUI
import TanninCore

struct GameSheetHeader: View {
    let game: LibraryGame
    let title: String
    let subtitle: String
    let close: () -> Void

    var body: some View {
        HStack(spacing: 13) {
            GameThumbnail(url: game.art.thumbnail, size: CGSize(width: 50, height: 50))
                .clipShape(.rect(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title2.bold()).lineLimit(2).accessibilityAddTraits(.isHeader)
                Text(subtitle).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 6)
            Button("Close", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly).buttonBorderShape(.circle)
                .keyboardShortcut(.cancelAction).help("Close")
        }
        .padding(.horizontal, 21).padding(.top, 19)
    }
}

struct GameSection<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: 15))
    }
}

struct GameSettingRow<Content: View>: View {
    let title: String
    let symbol: String
    var caption: String?
    var reset: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).frame(width: 20).foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                if let caption {
                    Text(caption).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                } else if reset != nil {
                    Text("Your choice").font(.callout).foregroundStyle(.tint)
                }
            }
            Spacer(minLength: 0)
            if let reset {
                Button("Reset \(title.lowercased())", systemImage: "arrow.counterclockwise", action: reset)
                    .help("Reset \(title.lowercased())")
                    .labelStyle(.iconOnly).buttonBorderShape(.circle).controlSize(.small)
            }
            content
        }
        .frame(minHeight: 29).padding(.vertical, 10)
    }
}

/// Load optional notes only for an open sheet, never while rendering the library.
extension AppModel {
    func historyForGame(_ id: String) async -> ProfileHistory? {
        guard let readiness = profileReadiness[id] else { return nil }
        let sample = fixtureActive ? readiness : nil
        return await Task.detached {
            try? ProfileHistory.read(id: id, store: GameProfileStore(paths: .app), sample: sample)
        }.value
    }
}

struct RevisionNotes: View {
    let entry: ProfileHistory.Entry
    let installed: Bool

    var body: some View {
        GameSection {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("Revision \(entry.revision.formatted(.number.grouping(.never)))")
                        .fontWeight(.semibold)
                    if installed { Text("Installed").foregroundStyle(.tint).font(.callout) }
                    Spacer()
                    if let date = entry.published {
                        Text(date.formatted(Date.FormatStyle(date: .long, time: .omitted, timeZone: .gmt)))
                            .foregroundStyle(.secondary).font(.callout)
                    }
                }
                ForEach(entry.changes.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(.tint).accessibilityHidden(true)
                        Text(entry.changes[index]).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.vertical, 13)
        }
    }
}

extension GameEdits {
    func describe(_ field: PersonalSetting) -> String {
        switch field {
        case .renderer: settings.layer.title
        case .wine: wine?.title ?? "Library"
        case .overlay: settings.performanceHUDOn ? "On" : "Off"
        case .frameCap: settings.frameCapValue == 0 ? "None" : "\(settings.frameCapValue) fps"
        case .tracing: settings.rayTracingOn ? "On" : "Off"
        case .metalFX: settings.metalFXOn ? "On" : "Off"
        case .metal4: settings.metal4On ? "On" : "Off"
        case .scale: settings.upscalingValue == 0 ? "Off" : "\(settings.upscalingValue.formatted())×"
        case .compile: settings.backgroundEffectsOn ? "On" : "Off"
        case .window: window?.description ?? "Off"
        }
    }
}
