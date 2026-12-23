import SwiftUI
import TanninCore

struct RenderersSection: View {
    @Environment(AppModel.self) private var model
    @State private var removal: RendererInventory.Removal?

    private var hasEngine: Bool { model.hasRendererEngine }

    var body: some View {
        let inventory = model.rendererInventory
        VStack(alignment: .leading, spacing: 9) {
            ComponentGroup(title: "Graphics") {
                d3dMetal(inventory)
                Divider()
                included("DXMT \(LayerStore.dxmtVersion)", "Direct3D 10 and 11 · 32-bit and 64-bit", .dxmt, inventory)
                Divider()
                included("DXVK \(LayerStore.dxvkVersion)", "Direct3D 11 through Vulkan · 64-bit", .dxvk, inventory)
                Divider()
                kosmicKrisp(inventory)
            }
            if hasEngine {
                Text("Counts use saved settings and exclude games waiting for setup.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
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

    private func d3dMetal(_ inventory: RendererInventory) -> some View {
        let title = model.status?.d3dMetalVersion.map { "D3DMetal \($0)" } ?? "D3DMetal"
        return ComponentRow(kind: .renderer, title: title, installed: model.d3dMetalIsAdded) {
            if model.d3dMetalIsAdded {
                Text("Direct3D 11 and 12 · 64-bit · \(inventory.counts[.d3dMetal, default: 0].gamesPhrase)")
            } else {
                Text("Apple’s Game Porting Toolkit · Required for Direct3D 12 · 64-bit")
            }
        } controls: {
            if model.d3dMetalIsAdded {
                Button("Replace…") { model.showD3DMetalSheet() }
                    .disabled(!model.canChooseD3DMetal)
                Menu("More options for D3DMetal", systemImage: "ellipsis.circle") {
                    Button("Show in Finder") { model.showD3DMetalInFinder() }
                    Divider()
                    Button("Remove…") { removal = inventory.removal }
                }
                .labelStyle(.iconOnly)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .imageScale(.large)
                .frame(width: 26, height: 26)
                .disabled(model.isBusy)
            } else if hasEngine {
                Button("Add…") { model.showD3DMetalSheet() }
                    .disabled(!model.canChooseD3DMetal)
            } else {
                Text("Requires Wine").foregroundStyle(.secondary)
            }
        }
    }

    private func kosmicKrisp(_ inventory: RendererInventory) -> some View {
        ComponentRow(kind: .renderer, title: "KosmicKrisp", installed: model.kosmicKrispIsAdded) {
            if model.kosmicKrispIsAdded {
                Text("Direct3D 9 to 11 and Vulkan · 64-bit · Experimental · \(inventory.counts[.kosmicKrisp, default: 0].gamesPhrase)")
            } else {
                Text("Newer Vulkan driver with DXVK \(KosmicKrisp.dxvkVersion) · Experimental · 64-bit · \(KosmicKrisp.downloadBytes.megabytes) to download")
            }
        } controls: {
            if model.kosmicKrispIsAdded {
                if model.status?.kosmicKrisp == .updateAvailable {
                    Button("Update") { Task { await model.addKosmicKrisp() } }.disabled(model.isBusy)
                }
                Button("Remove") { Task { await model.removeKosmicKrisp() } }.disabled(model.isBusy)
            } else if hasEngine {
                Button("Install") { Task { await model.addKosmicKrisp() } }.disabled(model.isBusy)
            } else {
                Text("Requires Wine").foregroundStyle(.secondary)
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

    private func included(_ title: String, _ what: String, _ renderer: GraphicsLayer, _ inventory: RendererInventory) -> some View {
        ComponentRow(kind: .renderer, title: title, installed: hasEngine) {
            Text(hasEngine ? "\(what) · \(inventory.counts[renderer, default: 0].gamesPhrase)" : what)
        } controls: {
            Text(hasEngine ? "Included with Wine" : "Comes with Wine").foregroundStyle(.secondary)
        }
    }
}
