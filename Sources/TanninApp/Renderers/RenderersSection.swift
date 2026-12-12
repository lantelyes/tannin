import SwiftUI
import TanninCore

/// The three renderers, as a list. D3DMetal is one of them; it differs only in how it arrives, which is from
/// the user's own copy of Apple's Game Porting Toolkit. DXMT and DXVK come inside each Wine engine.
struct RenderersSection: View {
    @Environment(AppModel.self) private var model
    @State private var removal: RendererInventory.Removal?

    private var hasEngine: Bool { model.hasRendererEngine }

    var body: some View {
        let inventory = model.rendererInventory
        Section {
            d3dMetal(inventory)
            included("DXMT \(LayerStore.dxmtVersion)", "Direct3D 10 and 11, 32-bit and 64-bit games.", .dxmt, inventory)
            included("DXVK \(LayerStore.dxvkVersion)", "Direct3D 11 through Vulkan, 64-bit games only.", .dxvk, inventory)
        } header: {
            Text("Renderers")
        } footer: {
            Text("Choose a renderer on each game’s page. Counts reflect saved settings and exclude games waiting for setup.")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog("Remove D3DMetal?", isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }
        ), presenting: removal) { review in
            Button("Remove", role: .destructive) { Task { await model.removeD3DMetal(review) } }
            Button("Cancel", role: .cancel) {}
        } message: { review in
            Text(removalMessage(review))
        }
    }

    // MARK: D3DMetal

    private func d3dMetal(_ inventory: RendererInventory) -> some View {
        LabeledContent {
            if model.d3dMetalIsAdded {
                StateLabel("Installed", .ok)
                Menu("More options for D3DMetal", systemImage: "ellipsis") {
                    Button("Replace…") { model.showD3DMetalSheet() }
                        .disabled(!model.canChooseD3DMetal)
                    Button("Show in Finder") { model.showD3DMetalInFinder() }
                    Divider()
                    Button("Remove…") { removal = inventory.removal }
                }
                .labelStyle(.iconOnly)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(model.isBusy)
            } else if hasEngine {
                Button("Add…") { model.showD3DMetalSheet() }
                    .disabled(!model.canChooseD3DMetal)
            } else {
                Text("Requires Wine").foregroundStyle(.secondary)
            }
        } label: {
            Label {
                Text(model.status?.d3dMetalVersion.map { "D3DMetal \($0)" } ?? "D3DMetal")
                if model.d3dMetalIsAdded {
                    Text("Direct3D 11 and 12, 64-bit games only. From Apple’s Game Porting Toolkit. \(inventory.counts[.d3dMetal, default: 0].gamesPhrase)")
                } else {
                    Text(hasEngine
                         ? "Direct3D 11 and 12, 64-bit games only. Free from Apple. Direct3D 12 games need it."
                         : "From Apple’s Game Porting Toolkit.")
                }
            } icon: {
                ComponentTile(kind: .renderer, isOnThisMac: model.d3dMetalIsAdded)
            }
        }
    }

    private func removalMessage(_ review: RendererInventory.Removal) -> String {
        let names = review.games.map(\.name)
        let first = names.isEmpty
            ? "No games are configured to switch to DXMT."
            : "\(ListFormatter.localizedString(byJoining: names)) will switch to DXMT."
        return first + "\n\nGames that need Direct3D 12 won’t start.\n\nTannin’s copy moves to the Trash. Your disk image stays in place."
    }

    // MARK: DXMT and DXVK

    private func included(_ title: String, _ what: String, _ renderer: GraphicsLayer, _ inventory: RendererInventory) -> some View {
        LabeledContent {
            if hasEngine {
                StateLabel("Included", .ok)
            } else {
                Text("With Wine").foregroundStyle(.secondary)
            }
        } label: {
            Label {
                Text(title)
                Text(hasEngine ? "\(what) \(inventory.counts[renderer, default: 0].gamesPhrase)" : what)
            } icon: {
                ComponentTile(kind: .renderer, isOnThisMac: hasEngine)
            }
        }
    }
}
