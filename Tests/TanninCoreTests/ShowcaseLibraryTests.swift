import Testing
@testable import TanninCore

struct ShowcaseLibraryTests {
    private func game(_ id: String, minutes: Int, installed: Bool = true) -> LibraryGame {
        LibraryGame(appID: id, name: "Title \(id)", install: installed ? .installed : .notInstalled,
                    launchOptions: "", minutesPlayed: minutes)
    }

    @Test func mostPlayedStaysScopedToInstalledTitles() {
        let current = game("101", minutes: 105)
        let popular = game("102", minutes: 250)
        let cloud = game("103", minutes: 701, installed: false)
        let library = Library(installed: [current, popular], notInstalled: [cloud])
        #expect(library.featuredGame == popular)
        #expect(library.shelf(including: "102") == [popular, current])
        #expect(library.shelf(including: "103", limit: 2) == [popular, cloud])
        #expect(library.shelf(including: "101", limit: 1) == [current])
        #expect(library.shelf(including: "101", limit: 0).isEmpty)
        #expect(library.shelf(including: "999") == [popular, current])
    }

    @Test func noPicturesNoInstallAndEmptyLibraries() {
        let first = game("100", minutes: 0, installed: false)
        let second = game("104", minutes: 0, installed: false)
        let library = Library(installed: [], notInstalled: [first, second])
        #expect(library.featuredGame == first)
        #expect(library.shelf(including: first.id) == [first, second])
        #expect(Library.empty.featuredGame == nil)
        #expect(Library.empty.shelf(including: first.id).isEmpty)
    }
}
