import Foundation
import Testing
@testable import TanninCore

@Suite struct SetupFlowTests {
    private let configured = Dictionary(uniqueKeysWithValues: Setup.Step.allCases.map { ($0, Setup.State.done("Ready")) })

    @Test func displayedProgressTracksTheVisibleBytes() throws {
        let pin = EngineSpec.forSetup.pin
        let progress = DownloadProgress(name: pin.name, received: 312_000_000, total: pin.size, isVerifying: false)
        let work = Setup.work(.init(step: .engine, download: progress))
        #expect(work.downloadStep == 1)
        let fraction = try #require(work.downloadFraction)
        #expect(fraction == 312_000_000 / Double(try #require(pin.size)))
        let valve = DownloadProgress(name: Pins.valveLinux.name, received: 1_000_000, total: Pins.valveLinux.size, isVerifying: false)
        let second = Setup.work(.init(step: .bridge, download: valve))
        #expect(second.downloadStep == 2)
        let received = try #require(second.received)
        let total = try #require(second.total)
        #expect(second.downloadFraction == Double(received) / Double(total))
        #expect(Setup.work(.init(step: .rosetta)).downloadFraction == nil)
        #expect(Setup.work(.init(step: .bridge)).downloadFraction == nil)
    }

    @Test func remainingExcludesResumableBytes() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Steam.app"))
        try FileManager.default.createDirectory(at: paths.downloads, withIntermediateDirectories: true)
        let partial = Downloader(paths: paths).destination(for: EngineSpec.forSetup.pin).appendingPathExtension("part")
        try Data(repeating: 0, count: 2048).write(to: partial)
        let bytes = Setup(paths: paths).remainingDownloadBytes()
        var pending = configured
        pending[.engine] = .ready
        pending[.bridge] = .ready
        pending[.steamPlay] = .ready
        let phase = SetupPhase(states: pending, progress: nil, failure: nil, steamPlay: .idle, remaining: bytes)
        guard case .before(_, let left, let fraction) = phase else { Issue.record("Setup should offer to continue"); return }
        #expect(left == Setup.downloadBytes - 2048)
        #expect(fraction > 0)
    }

    @Test func interruptedRegistrationAndReopenResumeOnlyTheUnfinishedStep() {
        var calls = [String]()
        let registration = SteamPlayAdd.idle.finish {
            calls.append("install")
        } register: {
            calls.append("register")
            throw ProfileError("Registration failed")
        } open: {
            calls.append("open")
        }
        let first = SetupPhase(states: configured, progress: nil, failure: nil, steamPlay: registration)
        #expect(first == .registrationFailed("Registration failed"))
        #expect(calls == ["install", "register"])
        let reopen = registration.finish {
            calls.append("install")
        } register: {
            calls.append("register")
        } open: {
            calls.append("open")
            throw CocoaError(.fileReadUnknown)
        }
        #expect(SetupPhase(states: configured, progress: nil, failure: nil, steamPlay: reopen) == .reopenFailed)
        #expect(calls == ["install", "register", "register", "open"])
        let done = reopen.finish {
            calls.append("install")
        } register: {
            calls.append("register")
        } open: {
            calls.append("open")
        }
        #expect(SetupPhase(states: configured, progress: nil, failure: nil, steamPlay: done) == .done)
        #expect(calls == ["install", "register", "register", "open", "open"])
    }

    @Test func deniedAccessSkipsRegistrationAndOpening() {
        let outcome = SteamPlayAdd.idle.finish {
            throw SteamAddonError.notPermitted
        } register: {
            Issue.record("Registration happened without permission")
        } open: {
            Issue.record("Steam opened without permission")
        }
        #expect(outcome == .refused)
    }

    @Test func verifyOnlyTheFinishedItemAgainstTheRefreshedPlan() {
        var status = TanninStatus(steamInstalled: true, steamPlay: .on, steamBuild: nil, steamRunning: false,
                                  steamIsValveSigned: false, addonLoaded: nil, updateFreeze: false, engineInstalled: true,
                                  engineWine: "11.23", d3dMetalVersion: nil, bridgeVersion: "1.3", runnerProblems: [])
        let remaining: [Upkeep.Item] = [.gameProfiles]
        #expect(status.verifies(.graphicsLayers, remaining: remaining))
        #expect(!status.verifies(.gameProfiles, remaining: remaining))
        #expect(!status.verifies(.gameProfiles, remaining: [.steamPlay]))
        status.runnerProblems = ["Missing file"]
        #expect(!status.verifies(.steamPlay, remaining: []))
        status.runnerProblems = []
        status.engineInstalled = false
        #expect(!status.verifies(.steamPlay, remaining: []))
    }
}
