import SwiftUI
import TanninCore

struct RenderersView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.status != nil {
            ScrollView {
                VStack(alignment: .leading, spacing: 23) {
                    if model.problem == .setupIncomplete {
                        SetupNoticeSection()
                            .padding(14)
                            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 16))
                    }
                    if !model.engines.isEmpty { EnginesSection() }
                    RenderersSection()
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        } else {
            ProgressView("Checking Steam…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Keep headers outside the group even when an action or optional row is missing.
struct ComponentGroup<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content }
                .padding(.horizontal, 15)
                .background(scheme == .dark ? Color.duskSurface : .black.opacity(0.035), in: .rect(cornerRadius: 16))
        }
    }
}

struct ComponentRow<Detail: View, Controls: View>: View {
    let kind: ComponentTile.Kind
    let title: String
    var installed = true
    @ViewBuilder var detail: Detail
    @ViewBuilder var controls: Controls

    var body: some View {
        HStack(spacing: 12) {
            ComponentTile(kind: kind, isOnThisMac: installed)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold))
                VStack(alignment: .leading, spacing: 4) { detail }
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) { controls }
                .fixedSize()
        }
        .padding(.vertical, 10)
        .frame(minHeight: 63)
        .accessibilityElement(children: .contain)
    }
}

extension Int {
    var gamesPhrase: String {
        switch self {
        case 0: "No games"
        case 1: "1 game"
        default: "\(self) games"
        }
    }
}
