import SwiftUI

/// The toolbar routes here from any game, from a menu bar shortcut or from a recovery action.
/// Keep the destination in the app model so secondary windows never change a hidden navigation stack.
struct ManageView: View {
    @Environment(AppModel.self) private var model

    private enum Page: CaseIterable, Identifiable {
        case steam, graphics, activity, diagnostics, general

        var id: Self { self }

        var title: String {
            switch self {
            case .steam: "Steam Play"
            case .graphics: "Wine & Graphics"
            case .activity: "Activity"
            case .diagnostics: "Diagnostics"
            case .general: "General"
            }
        }

        var symbol: String {
            switch self {
            case .steam: "gamecontroller"
            case .graphics: "square.3.layers.3d"
            case .activity: "arrow.down.to.line"
            case .diagnostics: "terminal"
            case .general: "gearshape"
            }
        }

        var route: SidebarSelection {
            switch self {
            case .steam: .steamPlay
            case .graphics: .renderers
            case .activity: .activity
            case .diagnostics: .logs
            case .general: .general
            }
        }
    }

    private var selected: Page {
        Page.allCases.first { $0.route == model.selection } ?? .steam
    }

    var body: some View {
        GeometryReader { proxy in
            let margin = min(52, max(18, (proxy.size.width - 560) / 15))
            let railWidth = min(218, max(174, proxy.size.width * 0.195))
            HStack(alignment: .top, spacing: 0) {
                rail
                    .frame(width: railWidth)
                    .padding(.leading, margin)
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(selected.title)
                            .font(.system(size: 27, weight: .bold))
                            .tracking(-0.7)
                            .accessibilityAddTraits(.isHeader)
                        if selected == .graphics || selected == .diagnostics {
                            Text(selected == .graphics
                                 ? "Games use the default Wine version unless you choose another in Game Settings."
                                 : "Preview a report before sharing it. Reports stay on this Mac until you copy them.")
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 5)
                    content
                        .scrollContentBackground(.hidden)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                // The grouped forms stop growing at 704 pt. Keep the other panels
                // and their headings aligned with those rows and their 20 pt insets.
                .frame(maxWidth: 744)
                .padding(.leading, margin * 0.4)
                .padding(.trailing, margin)
            }
            .padding(.top, 20)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color.duskBackground)
    }

    private var rail: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)
                Text("Tannin").font(.title2.bold())
            }
            .padding(.leading, 9)
            .padding(.bottom, 18)
            ForEach(Page.allCases) { page in
                let active = selected == page
                Button {
                    model.selection = page.route
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: page.symbol)
                            .frame(width: 18)
                            .accessibilityHidden(true)
                        Text(page.title)
                            .fontWeight(active ? .semibold : .medium)
                    }
                    .foregroundStyle(active ? Color.duskAccent : .primary)
                    .padding(.horizontal, 11)
                    .frame(maxWidth: .infinity, minHeight: 39, alignment: .leading)
                    .background(active ? Color.duskAccent.opacity(0.1) : .clear, in: .rect(cornerRadius: 11))
                    .contentShape(.rect(cornerRadius: 11))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Manage")
    }

    @ViewBuilder private var content: some View {
        switch selected {
        case .steam: SteamPlayView().contentMargins(.horizontal, 0, for: .scrollContent)
        case .graphics: RenderersView()
        case .activity: ActivityView().contentMargins(.horizontal, 0, for: .scrollContent)
        case .diagnostics: LogsView().padding(.horizontal, 20).padding(.bottom, 14)
        case .general: GeneralForm().contentMargins(.horizontal, 0, for: .scrollContent)
        }
    }
}
