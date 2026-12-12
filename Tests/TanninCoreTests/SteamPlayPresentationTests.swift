import Testing
@testable import TanninCore

@Suite struct SteamPlayPresentationTests {
    private var ready: TanninStatus {
        TanninStatus(steamInstalled: true, steamPlay: .on, steamBuild: nil, steamRunning: false,
                     steamIsValveSigned: false, addonLoaded: true, updateFreeze: false,
                     engineInstalled: true, engineWine: "11.23", d3dMetalVersion: nil,
                     bridgeVersion: "1.3", runnerProblems: [])
    }

    @Test func enabledAndHealthyAreDifferent() {
        var status = ready
        #expect(SteamPlayHealth(status: nil, issue: nil) == .checking)
        #expect(SteamPlayHealth(status: status, issue: nil) == .ready)
        for item in Upkeep.Item.allCases {
            #expect(SteamPlayHealth(status: status, issue: .update(item)).needsAttention)
        }
        #expect(SteamPlayHealth(status: status, issue: .permission).needsAttention)
        #expect(status.headline == .ready)
        status.addonLoaded = nil
        #expect(SteamPlayHealth(status: status, issue: nil) == .waiting)
        #expect(SteamPlayHealth(status: status, issue: .registration).needsAttention)
        status.addonLoaded = false
        #expect(SteamPlayHealth(status: status, issue: .update(.steamPlay)) == .blocked)
        status.steamPlay = .off
        #expect(SteamPlayHealth(status: status, issue: nil) == .blocked)
    }

    @Test func updateChecksRespectTheBuildCapability() {
        typealias Action = SteamPlayHealth.UnsupportedAction
        #expect(Action(canUpdate: false, checking: false, available: nil, canCheck: false) == .showLogs)
        #expect(Action(canUpdate: false, checking: true, available: "1.0", canCheck: true) == .showLogs)
        #expect(Action(canUpdate: true, checking: true, available: nil, canCheck: false) == .checking)
        #expect(Action(canUpdate: true, checking: false, available: "0.11.1", canCheck: true) == .install("0.11.1"))
        #expect(Action(canUpdate: true, checking: false, available: nil, canCheck: false) == .check(enabled: false))
        #expect(Action(canUpdate: true, checking: false, available: nil, canCheck: true) == .check(enabled: true))
    }

    @Test func navigationDoesNotStartSteamCommands() {
        var events: [SteamMenuCommand] = []
        for action in [GameAction.play, .retry, .running, .installing] {
            let command = SteamMenuCommand(action)
            #expect(!command.enabled(busy: true))
            command.perform(ifCurrent: command, busy: true) { events.append($0) }
        }
        SteamMenuCommand.openSteam.perform(ifCurrent: .openSteam, busy: true) { events.append($0) }
        SteamMenuCommand.play.perform(ifCurrent: SteamMenuCommand(.saveAndPlay), busy: false) { events.append($0) }
        #expect(events.isEmpty)
        SteamMenuCommand(.setup).perform(ifCurrent: .review, busy: true) { events.append($0) }
        #expect(events == [.review])
        SteamMenuCommand(.running).perform(ifCurrent: .showInSteam, busy: false) { events.append($0) }
        SteamMenuCommand(.retry).perform(ifCurrent: .play, busy: false) { events.append($0) }
        SteamMenuCommand.openSteam.perform(ifCurrent: .openSteam, busy: false) { events.append($0) }
        #expect(events == [.review, .showInSteam, .play, .openSteam])
    }

    @Test func shortcutOnlyNavigatesToAnotherPage() {
        #expect(SteamPlayHealth.showsUpdateShortcut(pending: true, busy: false, onSteamPlayPage: false))
        #expect(!SteamPlayHealth.showsUpdateShortcut(pending: true, busy: false, onSteamPlayPage: true))
        #expect(!SteamPlayHealth.showsUpdateShortcut(pending: false, busy: false, onSteamPlayPage: false))
        #expect(!SteamPlayHealth.showsUpdateShortcut(pending: true, busy: true, onSteamPlayPage: false))
    }

    @Test func staleSuccessCannotClearANewerFailure() {
        var revision = RefreshRevision()
        let earlier = revision.advance()
        let latest = revision.advance()
        #expect(!revision.accepts(earlier, cancelled: false))
        #expect(!revision.accepts(latest, cancelled: true))
        #expect(revision.accepts(latest, cancelled: false))
        revision.advance()
        #expect(!revision.accepts(latest, cancelled: false))
    }

    @Test func missingMaintenanceItemIsInsufficientEvidence() {
        #expect(!ready.verifies(.graphicsLayers, remaining: [.steamPlay]))
        #expect(ready.verifies(.graphicsLayers, remaining: [.gameProfiles]))
        var broken = ready
        broken.runnerProblems = ["Unavailable"]
        #expect(!broken.verifies(.graphicsLayers, remaining: []))
    }
}
