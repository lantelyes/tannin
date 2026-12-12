import SwiftUI
import TanninCore

/// Reserve the full fan before any artwork arrives. The cached pictures and their fallback
/// colors share the same Steam identifiers, independent of the order on disk.
struct SetupCoverBand: View {
    private static let games = ["1190460", "1151640", "1174180", "782330", "377160"]
    let pictures: [CGImage]?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picturesAreShown: Bool

    init(pictures: [CGImage]?) {
        self.pictures = pictures
        _picturesAreShown = State(initialValue: pictures != nil)
    }

    var body: some View {
        ZStack {
            ForEach(Array(Self.games.enumerated()), id: \.element) { position, appID in
                if let index = SetupArt.covers.firstIndex(where: { $0.appID == appID }) {
                    let distance = Double(position - 2)
                    SetupCover(tint: SetupArt.covers[index].tint,
                               picture: pictures.flatMap { $0.indices.contains(index) ? $0[index] : nil },
                               pictureOpacity: picturesAreShown ? 1 : 0)
                        .rotationEffect(.degrees(distance * 9))
                        .offset(x: distance * 85, y: abs(distance) * 8)
                }
            }
        }
        .frame(width: 520, height: 160)
        .accessibilityHidden(true)
        .onChange(of: pictures != nil) { _, arrived in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.35)) { picturesAreShown = arrived }
        }
    }
}
