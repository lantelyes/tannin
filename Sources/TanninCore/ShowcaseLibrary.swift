import Foundation

extension Library {
    /// Use the Steam account's real play time. A game without a cover remains selectable.
    public var featuredGame: LibraryGame? {
        let choices = installed.isEmpty ? notInstalled : installed
        return choices.max { $0.minutesPlayed < $1.minutesPlayed }
    }

    public func shelf(including id: String, limit: Int = 18) -> [LibraryGame] {
        guard limit > 0 else { return [] }
        let candidates = installed.isEmpty ? notInstalled : installed
        let ranked = candidates.sorted {
            if $0.minutesPlayed != $1.minutesPlayed { return $0.minutesPlayed > $1.minutesPlayed }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        var visible = Array(ranked.prefix(limit))
        if !visible.contains(where: { $0.appID == id }), let extra = game(id) {
            visible = Array(visible.prefix(limit - 1)) + [extra]
        }
        return visible
    }
}
