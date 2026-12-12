import Foundation

public enum AppMoveError: Error, CustomStringConvertible {
    case notAnApp(URL)
    case alreadyThere(URL)
    case incompatible
    case changed

    public var description: String {
        switch self {
        case let .notAnApp(url): "There is no app at \(url.path)."
        case .incompatible: "Tannin couldn’t verify the app’s identity and version. No apps were replaced."
        case .changed: "The app in Applications changed. Check both copies and try again."
        case let .alreadyThere(url): "The app is already at \(url.path)."
        }
    }
}

/// Puts a copy of an app into an Applications folder, with a way back until the copy has been opened.
///
/// The order is chosen so that a failure at any point leaves things as they were: the app is copied
/// under a temporary name first, an older copy is only set aside once that copy is complete, and the
/// app that was copied from is left alone until the caller says the new copy works.
public struct AppMove: Sendable {
    /// Sets an older copy aside and says where it went, so it can be put back.
    public typealias Retire = @Sendable (URL) throws -> URL?

    public enum Decision: Equatable, Sendable {
        case install
        case openInstalled(installed: String, incoming: String)
        case replace(installed: String, incoming: String)
    }

    /// Read the actual metadata on disk. Bundle can cache a previous copy at the same URL.
    private struct Version {
        var release: String
        var build: String
        var label: String { release == build ? release : "\(release) (\(build))" }

        init(_ url: URL) throws {
            guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                  let data = try? Data(contentsOf: url.appending(path: "Contents/Info.plist")),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  plist["CFBundleIdentifier"] as? String == "io.github.lantelyes.Tannin",
                  let name = plist["CFBundleShortVersionString"] as? String,
                  let number = plist["CFBundleVersion"] as? String,
                  [name, number].allSatisfy({ $0.range(of: #"^[0-9]+(?:\.[0-9]+)*$"#, options: .regularExpression) != nil })
            else { throw AppMoveError.incompatible }
            release = name
            build = number
        }

        func newer(than other: Version) -> Bool {
            for (a, b) in [(release, other.release), (build, other.build)] {
                let left = a.split(separator: ".")
                let right = b.split(separator: ".")
                for index in 0..<max(left.count, right.count) {
                    let x = index < left.count ? String(left[index]) : "0"
                    let y = index < right.count ? String(right[index]) : "0"
                    let order = x.compare(y, options: .numeric)
                    if order != .orderedSame { return order == .orderedDescending }
                }
            }
            return false
        }
    }

    public func decision() throws -> Decision {
        try decision(incoming: source)
    }

    private func decision(incoming: URL) throws -> Decision {
        let incoming = try Version(incoming)
        guard FileManager.default.fileExists(atPath: destination.path) else { return .install }
        let installed = try Version(destination)
        return incoming.newer(than: installed)
            ? .replace(installed: installed.label, incoming: incoming.label)
            : .openInstalled(installed: installed.label, incoming: incoming.label)
    }

    public struct Placed: Sendable {
        public let app: URL
        /// Where the copy that was already there went, if there was one.
        let replaced: URL?
    }

    public let source: URL
    public let folder: URL
    private let retire: Retire

    public init(source: URL, into folder: URL, retire: @escaping Retire = AppMove.moveToTrash) {
        self.source = source
        self.folder = folder
        self.retire = retire
    }

    public var destination: URL { folder.appending(path: source.lastPathComponent) }

    /// `/Applications` when this account may write there, otherwise the Applications folder in the home folder.
    public static func applicationsFolder(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        let shared = URL(fileURLWithPath: "/Applications")
        return FileManager.default.isWritableFile(atPath: shared.path) ? shared : home.appending(path: "Applications")
    }

    public static let moveToTrash: Retire = { url in
        var trashed: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        return trashed as URL?
    }

    /// Copies the app into the folder and clears the mark macOS puts on downloads, which the copy would
    /// otherwise carry with it. An older copy in the folder is set aside.
    public func place(approved: Decision = .install) throws -> Placed {
        let files = FileManager.default
        guard source.pathExtension == "app", files.fileExists(atPath: source.path) else {
            throw AppMoveError.notAnApp(source)
        }
        guard source.standardizedFileURL.path != destination.standardizedFileURL.path else {
            throw AppMoveError.alreadyThere(destination)
        }
        guard try decision() == approved else { throw AppMoveError.changed }
        if case .openInstalled = approved { throw AppMoveError.changed }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        let staging = folder.appending(path: ".\(source.lastPathComponent).moving-\(UUID().uuidString)")
        var replaced: URL?
        do {
            try files.copyItem(at: source, to: staging)
            _ = try? Shell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staging.path])
            guard try decision(incoming: staging) == approved else { throw AppMoveError.changed }
            if case .replace = approved {
                replaced = try retire(destination)
            }
            try files.moveItem(at: staging, to: destination)
        } catch {
            try? files.removeItem(at: staging)
            if let replaced, !files.fileExists(atPath: destination.path) {
                try? files.moveItem(at: replaced, to: destination)
            }
            throw error
        }
        return Placed(app: destination, replaced: replaced)
    }

    /// Takes the new copy away again and puts back the one it replaced.
    public func undo(_ placed: Placed) {
        let files = FileManager.default
        try? files.removeItem(at: placed.app)
        if let replaced = placed.replaced {
            try? files.moveItem(at: replaced, to: placed.app)
        }
    }

    /// Sets aside the app that was copied from, once the new copy is known to open.
    public func retireSource() {
        _ = try? retire(source)
    }
}
