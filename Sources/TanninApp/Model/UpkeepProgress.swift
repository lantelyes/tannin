import TanninCore

/// Where the after-update step stands, for the rows at the top of the Steam Play page.
enum UpkeepProgress: Equatable {
    case working(Upkeep.Item)
    case finished
    case completed(Upkeep.Item)
    case permissionDenied(Upkeep.Item)
    /// The operation failed. No assumptions are made about rollback.
    case failed(Upkeep.Item, String)
}
