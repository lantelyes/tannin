import Foundation
import Testing
@testable import TanninCore

@Suite struct WineImpactReviewTests {
    private let backup = EnvironmentCopy.Info(made: Date(timeIntervalSince1970: 10),
                                              fromWine: "11.17", toWine: "11.19")

    private func review(_ entries: [WineImpact.Entry], removing: Bool = false) -> WineImpact {
        WineImpact(operation: removing ? .remove : .makeDefault, version: .wine1123,
                   fallback: .wine1119, entries: entries)
    }

    @Test func singleAndLongReviewsKeepAllAffectedEntries() {
        for count in [0, 1, 50] {
            let entries = (0..<count).map { index in
                WineImpact.Entry(id: String(index + 1), wine: .wine1119, assignment: .followsDefault,
                                 hasEnvironment: true, backup: index == count - 1 ? backup : nil)
            }
            let change = review(entries)
            #expect(change.moving == entries)
            #expect(change.staying.isEmpty)
            #expect(change.replacesBackup == (count > 0))
        }
    }

    @Test func pinnedGamesStayInDisclosureAndProfileBlocksRemoval() {
        let game = WineImpact.Entry(id: "1", wine: .wine1123, assignment: .pinned,
                                    hasEnvironment: true, backup: backup)
        let required = WineImpact.Entry(id: "1174180", wine: .wine1123, assignment: .profile,
                                        hasEnvironment: true, backup: nil)
        let change = review([game, required])
        #expect(change.moving.isEmpty)
        #expect(change.staying == [game, required])
        #expect(!change.replacesBackup)
        let removal = review([game, required], removing: true)
        #expect(removal.blocked == [required])
        #expect(removal.staying.isEmpty)
        #expect(!removal.replacesBackup)
        #expect(review([game], removing: true).replacesBackup)
    }

    @Test func olderCopyWithoutAnExistingEnvironmentIsNotReplaced() {
        let entry = WineImpact.Entry(id: "1", wine: .wine1119, assignment: .followsDefault,
                                     hasEnvironment: false, backup: backup)
        let change = review([entry])
        #expect(!change.replacesBackup)
    }
}
