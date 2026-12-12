import Foundation
import Testing
@testable import TanninCore

@Suite struct TransferPresentationTests {
    private let bridge = Pin(name: Pins.notProton.name, urls: [], sha256: "", size: 74)
    private let wine = Pin(name: Pins.engine1119.name, urls: [], sha256: "", size: 479)

    @Test func filePositionAndBytesUseOneOrderedPlan() throws {
        let plan = UpkeepDownloads(pins: [bridge, wine])
        #expect(plan.remaining == 553)
        let first = DownloadProgress(name: bridge.name, received: 50, total: bridge.size, isVerifying: false)
        let second = DownloadProgress(name: wine.name, received: 212, total: wine.size, isVerifying: false)
        #expect(plan.caption(for: first) == "Download 1 of 2 · Steam bridge")
        #expect(plan.caption(for: second) == "Download 2 of 2 · Wine 11.19")
        let fraction = try #require(second.fraction)
        #expect((0.44...0.45).contains(fraction))
        let unknown = Pin(name: "unknown", urls: [], sha256: "")
        let noEstimate = UpkeepDownloads(pins: [bridge, unknown])
        #expect(noEstimate.remaining == nil)
        #expect(noEstimate.pending.count == 2)
        #expect(DownloadProgress(name: unknown.name, received: 25, total: nil, isVerifying: false).fraction == nil)
    }

    @Test func cachedAndPartialTransfersUseOnlyRemainingBytes() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = Paths(home: home, steamApp: home.appending(path: "Steam.app"))
        try FileManager.default.createDirectory(at: paths.downloads, withIntermediateDirectories: true)
        let downloader = Downloader(paths: paths)
        let cached = downloader.destination(for: bridge)
        let pending = downloader.destination(for: wine).appendingPathExtension("part")
        try Data(repeating: 0, count: 74).write(to: cached)
        try Data(repeating: 0, count: 212).write(to: pending)
        let plan = UpkeepDownloads(pins: [bridge, wine], downloader: downloader)
        #expect(plan.remaining == 267)
        #expect(plan.pins == [bridge, wine])
        #expect(plan.pending == [wine])
        let resumed = DownloadProgress(name: wine.name, received: 212, total: wine.size, isVerifying: false)
        #expect(plan.caption(for: resumed) == "Download 1 of 1 · Wine 11.19")
        try Data(repeating: 0, count: 480).write(to: pending)
        #expect(downloader.remainingBytes(for: wine) == 479)
        try Data(repeating: 0, count: 479).write(to: downloader.destination(for: wine))
        let noDownload = UpkeepDownloads(pins: [bridge, wine], downloader: downloader)
        #expect(noDownload.remaining == 0)
        #expect(noDownload.pending.isEmpty)
        #expect(plan.remaining == 267)
    }

    @Test func lateEventsCannotUndoVerificationInstallationOrRetry() {
        let plan = UpkeepDownloads(pins: [bridge, wine])
        var state = UpkeepTransfer()
        let first = state.begin()
        let early = DownloadProgress(name: bridge.name, received: 54, total: bridge.size, isVerifying: false)
        let current = DownloadProgress(name: wine.name, received: 212, total: wine.size, isVerifying: false)
        let verifying = DownloadProgress(name: wine.name, received: 479, total: wine.size, isVerifying: true)
        state.record(.file(current, plan), for: first)
        state.record(.file(early, plan), for: first)
        #expect(state.download == current)
        state.record(.file(verifying, plan), for: first)
        state.record(.file(current, plan), for: first)
        #expect(state.download == verifying)
        #expect(plan.caption(for: verifying) == "Verifying Wine 11.19…")
        state.record(.installing, for: first)
        state.record(.file(verifying, plan), for: first)
        #expect(state.download == nil)
        #expect(state.isInstalling)
        let second = state.begin()
        state.record(.file(early, plan), for: second)
        state.record(.file(current, plan), for: first)
        state.record(.installing, for: first)
        #expect(state.download == early)
        #expect(!state.isInstalling)
    }

    @Test func discardedOrEmptyDownloadHasNoStoppedProgress() {
        let engine = EngineSpec.forSetup.pin
        let progress = SetupProgress(step: .engine, download: DownloadProgress(
            name: engine.name, received: 500, total: engine.size, isVerifying: false))
        let discarded = SetupFailure(DownloadError.wrongSize(name: engine.name, expected: 600, actual: 500), during: progress)
        let stopped = SetupFailure(DownloadError.allSourcesFailed(name: engine.name, lastError: "Offline"), during: progress)
        let unknown = Setup.work(.init(step: .engine, download: .init(
            name: engine.name, received: 500, total: nil, isVerifying: false)))
        #expect(unknown.downloadFraction == nil)
        #expect(unknown.received == 500)
        #expect(!Setup.work(discarded.progress).hasRetainedBytes)
        #expect(Setup.work(stopped.progress).hasRetainedBytes)
        #expect(!Setup.work(.init(step: .engine, download: .init(
            name: engine.name, received: 0, total: engine.size, isVerifying: false))).hasRetainedBytes)
    }

    @Test func setupFollowsTheBestAvailableGameAndPreservesSelectionWithinThatGroup() {
        let first = LibraryGame(appID: "1", name: "First", install: .installed)
        let second = LibraryGame(appID: "2", name: "Second", install: .installed)
        let installing = LibraryGame(appID: "3", name: "Downloading", install: .installing)
        let available = LibraryGame(appID: "4", name: "Available", install: .notInstalled)
        let library = Library(installed: [installing, first, second], notInstalled: [available])
        #expect(SetupDestination(library: library, selected: "2", scanned: true) == .installed("2"))
        #expect(SetupDestination(library: library, selected: "4", scanned: true) == .installed("1"))
        #expect(SetupDestination(library: library, selected: "missing", scanned: true) == .installed("1"))
        let waiting = Library(installed: [installing], notInstalled: [available])
        #expect(SetupDestination(library: waiting, selected: nil, scanned: true) == .installing("3"))
        let fresh = Library(installed: [], notInstalled: [available])
        #expect(SetupDestination(library: fresh, selected: nil, scanned: true) == .notInstalled("4"))
        #expect(SetupDestination(library: .empty, selected: nil, scanned: false) == .scanning)
        #expect(SetupDestination(library: .empty, selected: nil, scanned: true) == .empty)
    }
}
