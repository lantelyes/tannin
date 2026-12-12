/// A refresh can be superseded by a later read or by a saved setting.
package struct RefreshRevision {
    private var current = 0
    package init() {}

    @discardableResult
    package mutating func advance() -> Int {
        current += 1
        return current
    }

    package func accepts(_ revision: Int, cancelled: Bool) -> Bool {
        !cancelled && revision == current
    }
}

extension TanninStatus {
    /// An empty plan alone is ambiguous. A missing engine or a broken runner can
    /// also prevent work from being listed. Confirm the item on the refreshed install.
    public func verifies(_ item: Upkeep.Item, remaining: [Upkeep.Item]) -> Bool {
        guard steamInstalled, engineInstalled, runnerProblems.isEmpty, !remaining.contains(item) else { return false }
        // A shared upgrade subsumes older renderer and catalog maintenance.
        if item != .steamPlay, remaining.contains(.steamPlay) { return false }
        return true
    }
}
