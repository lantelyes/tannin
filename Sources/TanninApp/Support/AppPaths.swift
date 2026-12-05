import Foundation
import TanninCore

extension Paths {
    /// Where the app reads and writes: this Mac's own home folder and Steam, unless TANNIN_HOME and
    /// TANNIN_STEAM_APP say otherwise (see `Paths.live`).
    static let app: Paths = .live
}
