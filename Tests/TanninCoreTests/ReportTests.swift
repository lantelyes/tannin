import Foundation
import Testing
@testable import TanninCore

@Suite struct ReportTests {
    private let status = TanninStatus(
        steamInstalled: true, steamPlay: .on, steamBuild: "1234", steamRunning: false, steamIsValveSigned: false,
        addonLoaded: true, updateFreeze: false, engineInstalled: true, engineWine: "11.19",
        d3dMetalVersion: nil, bridgeVersion: "1.3.0", runnerProblems: [])
    private let games: [SteamPlayReport.Game] = [
        .init(id: "1174180", name: "Red Dead Redemption 2", wine: "11.23", renderer: .automatic,
              readiness: .ready, wantsVulkan: true, fixedWindow: nil),
        .init(id: "42", name: "Unrelated game", wine: "11.19", renderer: .dxmt,
              readiness: nil, wantsVulkan: false, fixedWindow: nil)
    ]

    private func line(_ message: String, id: Int = 1) -> LogLine {
        LogLine(id: id, time: "10:14:18", level: .info, source: "launch", message: message)
    }

    @Test func selectionAndReadinessStaySeparateAndPrivate() {
        let states: [(ProfileReadiness?, String?)] = [
            (nil, nil), (.off, nil), (.ready, "Ready"),
            (.install(.wine1123, bytes: 321), "Needs setup"), (.use(.wine1123), "Needs setup"),
            (.apply, "Needs setup"), (.update, "Update available"), (.recover, "Setup interrupted"),
            (.reopen, "Reopen Steam"), (.blocked("broken /Users/private/account/token"), "Blocked")
        ]
        for (readiness, expected) in states {
            let summary = ProfileSummary(readiness)
            let title = readiness == nil ? "None" : expected == nil ? "Off" : "On"
            #expect(summary.selection.rawValue == title)
            #expect(summary.status == expected)
            let game = SteamPlayReport.Game(id: "1174180", name: "RDR2", wine: "11.23", renderer: .automatic,
                                            readiness: readiness, wantsVulkan: true, fixedWindow: nil)
            let source = SteamPlayReport(version: "0.11.0", status: status, games: [game], visible: [], selected: nil)
            let text = source.review(.init(gameID: game.id), paths: nil).text
            #expect(text.contains("\nProfile · \(title)\n"))
            if let expected {
                #expect(text.contains("\nStatus · \(expected)\n"))
            } else {
                #expect(!text.contains("\nStatus · "))
            }
            #expect(!text.contains("private"))
            #expect(text.contains("Next launch · Vulkan from game profile") == (readiness == .ready))
            #expect(text.contains("Game renderer in Wine log · Unknown"))
        }
    }

    @Test func copyUsesOnlyTheTextReviewedForTheCurrentScope() {
        let narrow = SteamPlayReport.Scope(gameID: "1174180")
        let broad = SteamPlayReport.Scope(gameID: "1174180", library: true)
        let another = SteamPlayReport.Scope(gameID: "42")
        var copies: [String] = []
        let source = SteamPlayReport(version: "0.11.0", status: status, games: games,
                                    visible: [line("app 1174180 running"), line("app 42 running", id: 2)],
                                    selected: nil)
        let previous = source.review(broad, paths: nil)
        #expect(previous.text.contains("Unrelated game"))
        #expect(!previous.copy(for: narrow) { copies.append($0); return true })
        #expect(!previous.copy(for: another) { copies.append($0); return true })
        #expect(copies.isEmpty)
        let current = source.review(narrow, paths: nil)
        #expect(!current.text.contains("Unrelated game"))
        #expect(!current.text.contains("app 42 running"))
        #expect(!current.copy(for: narrow) { _ in false })
        #expect(current.copy(for: narrow) { copies.append($0); return true })
        #expect(copies == [current.text])
    }

    @Test func reportsOfDifferentLengthsCopyEveryVisibleLineExactlyOnce() {
        for count in [0, 3, 60] {
            let lines = (0..<count).map { line("app 42 exited with status \($0)", id: $0) }
            let source = SteamPlayReport(version: "0.11.0", status: status, games: games,
                                         visible: lines, selected: nil)
            let scope = SteamPlayReport.Scope(gameID: "42")
            let review = source.review(scope, paths: nil)
            let expected = lines.map(\.text)
            let actual = review.text.components(separatedBy: "\n").filter { $0.contains("app 42") }
            #expect(actual == expected)
            var copied: String?
            #expect(review.copy(for: scope) { copied = $0; return true })
            #expect(copied == review.text)
        }
    }

    @Test func selectedLineDoesNotLeakTheLibraryOrOtherVisibleLines() {
        let focus = line("app 1174180 running")
        let source = SteamPlayReport(version: "0.11.0", status: status, games: games,
            visible: [focus, line("app 1174180 exited with status 0", id: 2), line("app 42 running", id: 3)],
            selected: focus)
        let report = source.text(gameID: source.suggestedGame, includeLibrary: false, paths: nil)
        #expect(source.suggestedGame == "1174180")
        #expect(report.contains(focus.text))
        #expect(!report.contains("exited"))
        #expect(!report.contains("Unrelated"))
        #expect(!report.contains("app 42"))
        #expect(report.contains("Next launch · Vulkan from game profile"))
        #expect(report.contains("Window coverage · Unknown"))
        #expect(report.contains("Game renderer in Wine log · Unknown"))
        #expect(source.text(gameID: "1174180", includeLibrary: true, paths: nil).contains("Unrelated game"))
    }

    @Test func multipleGameIDsHaveNoAssumedOwner() {
        let source = SteamPlayReport(version: "0.11.0", status: status, games: games,
            visible: [line("app 42 running"), line("app 1174180 running", id: 2)], selected: nil)
        #expect(source.suggestedGame == nil)
        #expect(!source.text(gameID: nil, includeLibrary: false, paths: nil).contains("Unrelated"))
        let chosen = source.text(gameID: "42", includeLibrary: false, paths: nil)
        #expect(!chosen.contains("1174180"))
        #expect(chosen.contains("app 42 running"))
        #expect(!chosen.contains("Vulkan"))
    }

    @Test func privacyFilterOmitsPrivateDataInEveryLogColumn() {
        let raw = LogLine(id: 1, time: "secret", level: .warning, source: "token=secret",
                          message: "app 1174180 running /Users/secret/login.txt auth=secret")
        let output = SteamPlayReport.reportLine(raw)
        #expect(!output.contains("secret"))
        #expect(output.contains("omitted for privacy"))
        #expect(output.contains("Warning"))
        #expect(raw.text.contains("auth=secret"))
    }

    @Test func versionFieldsCannotLeakFilePathsAndForeignToolDetails() {
        var broken = status
        broken.bridgeVersion = "/Users/private/path"
        broken.d3dMetalVersion = "token=private"
        broken.steamBuild = "Authorization: private"
        broken.steamPlay = .foreign("/Users/private/tool")
        let source = SteamPlayReport(version: "0.11.0", status: broken, games: games,
                                     visible: [line("session=private")], selected: nil)
        let report = source.text(gameID: nil, includeLibrary: false, paths: nil)
        #expect(!report.contains("private"))
        #expect(report.contains("Another tool is installed"))
        #expect(report.contains("omitted for privacy"))
    }

    @Test func includesOnlyMostRecentVisibleEvents() {
        let lines = (0..<65).map { line("app 42 exited with status \($0)", id: $0) }
        let source = SteamPlayReport(version: "0.11.0", status: status, games: games, visible: lines, selected: nil)
        let report = source.text(gameID: "42", includeLibrary: false, paths: nil)
        #expect(report.contains("status 59"))
        #expect(!report.contains("status 60"))
    }

    @Test func rendererRequiresEvidenceFromTheLaunchedProgram() {
        let session = "=== launching (waitforexitandrun): /runner/wine /games/Game.exe -arg ==="
        let log = "info:  Game: helper.exe\ninfo:  DXVK: v1\nMoltenVK loaded\n"
        #expect(SteamPlayReport.rendererEvidence(session: session, wineLog: log) == nil)
        #expect(SteamPlayReport.rendererEvidence(session: session, wineLog: log + "info:  Game: Game.exe\ninfo:  DXVK: v1\n") == "DXVK")
    }

    @Test func displayRequestNeverAssertsActualWindowCoverage() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let path = home.appending(path: "users/steamuser/Documents/Rockstar Games/Red Dead Redemption 2/Settings/system.xml")
        let xml = """
        <rage__fwuiSystemSettingsCollection><video>
        <windowed value="0"/><screenWidth value="3024"/><screenHeight value="1964"/>
        </video></rage__fwuiSystemSettingsCollection>
        """
        try ProfileAuthoring.write(Data(xml.utf8), to: path)
        let parsed = try RDR2Video(drive: home)
        #expect(parsed?.requestedDisplay == "Fullscreen · 3024 × 1964")
        #expect(try Data(contentsOf: path) == Data(xml.utf8))
    }
}
