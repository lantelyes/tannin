import TanninCore

extension ProfileReadiness {
    var needsSetup: Bool {
        switch self {
        case .ready, .off: false
        default: true
        }
    }
}
