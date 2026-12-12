import Foundation

extension Downloader {
    /// A size match is sufficient for an estimate. fetch still verifies every cached archive.
    public func remainingBytes(for pin: Pin) -> Int64? {
        guard let size = pin.size else { return nil }
        let file = destination(for: pin)
        if Hashing.fileSize(file) == size { return 0 }
        let partial = Hashing.fileSize(file.appendingPathExtension("part")) ?? 0
        return partial > size ? size : size - partial
    }
}

/// Keep the starting estimate and the file positions fixed for one attempt, even as the cache fills.
public struct UpkeepDownloads: Equatable, Sendable {
    public let pins: [Pin]
    public let pending: [Pin]
    public let remaining: Int64?

    public init(pins: [Pin], downloader: Downloader? = nil) {
        self.pins = pins
        var pending: [Pin] = []
        var remaining: Int64? = 0
        for pin in pins {
            let bytes = downloader?.remainingBytes(for: pin) ?? pin.size
            guard bytes != 0 else { continue }
            pending.append(pin)
            if let bytes, let subtotal = remaining {
                remaining = subtotal + bytes
            } else {
                remaining = nil
            }
        }
        self.pending = pending
        self.remaining = remaining
    }

    public func caption(for progress: DownloadProgress) -> String {
        let title = EngineSpec.all.first { $0.pin.name == progress.name }?.title
            ?? (progress.name == Pins.notProton.name ? "Steam bridge" : progress.name)
        if progress.isVerifying { return "Verifying \(title)…" }
        guard let index = pending.firstIndex(where: { $0.name == progress.name }) else {
            // A previously cached file failed verification, so we need a new copy.
            return "Downloading \(title)…"
        }
        return "Download \(index + 1) of \(pending.count) · \(title)"
    }
}

/// Delayed callbacks must never move the UI back to an earlier file or an earlier attempt.
public struct UpkeepTransfer: Equatable, Sendable {
    public enum Event: Sendable {
        case file(DownloadProgress, UpkeepDownloads)
        case installing
    }

    private var attempt: UUID?
    public private(set) var plan: UpkeepDownloads?
    public private(set) var download: DownloadProgress?
    public private(set) var isInstalling = false

    public init() {}

    public mutating func begin() -> UUID {
        self = Self()
        let id = UUID()
        attempt = id
        return id
    }

    public mutating func record(_ event: Event, for id: UUID) {
        guard attempt == id, !isInstalling else { return }
        switch event {
        case let .file(progress, plan):
            guard let index = plan.pins.firstIndex(where: { $0.name == progress.name }) else { return }
            if let last = download, let previous = plan.pins.firstIndex(where: { $0.name == last.name }) {
                guard index >= previous else { return }
                if index == previous && (last.isVerifying || progress.received < last.received) { return }
            }
            self.plan = plan
            self.download = progress
        case .installing:
            download = nil
            isInstalling = true
        }
    }
}
