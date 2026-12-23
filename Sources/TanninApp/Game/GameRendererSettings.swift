import SwiftUI
import TanninCore

/// Offer only settings supported by the selected or automatic Direct3D renderer.
struct GameRendererSettings: View {
    @Binding var draft: SettingsDraft
    let renderer: GraphicsLayer?

    var body: some View {
        Text(renderer.map { "\($0.title) settings" } ?? "Direct3D settings")
            .font(.headline).padding(.leading, 4)
        GameSection {
            GameSettingRow(title: "Frame cap", symbol: "speedometer",
                           reset: reset(to: GameSettings.Default.frameCap, binding: $draft.frameCap)) {
                Picker("Frame cap", selection: $draft.frameCap) {
                    ForEach(Set(SettingsDraft.frameCaps + [draft.frameCap]).sorted(), id: \.self) { cap in
                        Text(cap == 0 ? "None" : "\(cap) fps").tag(cap)
                    }
                }.labelsHidden().fixedSize()
            }
            switch renderer {
            case .d3dMetal:
                Divider()
                toggle(.tracing, symbol: "sun.max", caption: "Improves lighting at the cost of frame rate.",
                       value: $draft.rayTracing, standard: GameSettings.Default.rayTracing)
                Divider()
                toggle(.metalFX, symbol: "arrow.up.left.and.arrow.down.right",
                       caption: "Use Apple’s upscaler when DLSS is on in the game.",
                       value: $draft.metalFX, standard: GameSettings.Default.metalFX)
                Divider()
                toggle(.metal4, symbol: "square.3.layers.3d", caption: "Turn off to use Metal 3.",
                       value: $draft.metal4, standard: GameSettings.Default.metal4)
            case .dxmt:
                Divider()
                GameSettingRow(title: "Upscaling", symbol: "arrow.up.left.and.arrow.down.right",
                               caption: "Use MetalFX to enlarge a lower-resolution image.",
                               reset: reset(to: GameSettings.Default.upscaling, binding: $draft.upscaling)) {
                    Picker("Upscaling", selection: $draft.upscaling) {
                        ForEach(GameSettings.upscalingFactors, id: \.self) { factor in
                            Text(factor == 0 ? "Off" : "\(factor.formatted())×").tag(factor)
                        }
                    }.labelsHidden().fixedSize()
                }
            case .dxvk:
                Divider()
                toggle(.compile, symbol: "sparkles",
                       caption: "Reduces stutter. Some effects may appear a moment later.",
                       value: $draft.backgroundEffects, standard: GameSettings.Default.backgroundEffects)
            case .kosmicKrisp, .automatic, nil:
                EmptyView()
            }
        }
    }

    private func toggle(_ field: PersonalSetting, symbol: String, caption: String,
                        value: Binding<Bool>, standard: Bool) -> some View {
        GameSettingRow(title: field.rawValue, symbol: symbol, caption: caption,
                       reset: reset(to: standard, binding: value)) {
            Toggle(field.rawValue, isOn: value).toggleStyle(.switch).labelsHidden()
        }
    }

    private func reset<Value: Equatable>(to standard: Value, binding: Binding<Value>) -> (() -> Void)? {
        guard binding.wrappedValue != standard else { return nil }
        return { binding.wrappedValue = standard }
    }
}
