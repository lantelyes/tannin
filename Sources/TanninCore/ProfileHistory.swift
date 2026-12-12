import Foundation

/// Display-only metadata. Do not include this in recipe validation, fingerprints or readiness.
public struct ProfileHistory: Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable, Identifiable {
        public let revision: Int
        public let date: String
        public let changes: [String]
        public var id: Int { revision }

        public var published: Date? {
            let style = Date.ISO8601FormatStyle().year().month().day()
            guard let result = try? style.parse(date), style.format(result) == date else { return nil }
            return result
        }
    }

    public let installed: Int?
    public let available: Int
    public let requiredWine: EngineSpec
    public let entries: [Entry]
    public let isDraft: Bool

    public var additions: [Entry] {
        guard let installed, installed < available else { return [] }
        return entries.filter { $0.revision > installed && $0.revision <= available }
    }

    public static func read(id: String, store: GameProfileStore, sample: ProfileReadiness? = nil) throws -> Self {
        let catalog = try sample == nil ? store.effectiveCatalog(id) : store.catalog
        let game = try catalog.load(id).game
        guard let spec = EngineSpec.all.first(where: { $0.build == game.engine }) else {
            throw ProfileError("Unsupported Wine version.")
        }
        let tool = ProfileSteamTool(store: store, spec: spec)
        let staged = ProfileCatalog(root: tool.directory.appending(path: "Profiles"))
        let installed: Int?
        let draft = catalog.root.standardizedFileURL != store.catalog.root.standardizedFileURL
        if let sample {
            installed = sample == .update ? 1 : sample == .ready ? game.revision : nil
        } else if draft || SteamConfig(paths: store.paths).compatTool(appID: id) != tool.name {
            installed = nil
        } else {
            installed = try? staged.load(id).game.revision
        }
        return Self(installed: installed, available: game.revision, requiredWine: spec,
                    entries: (try? catalog.history(for: id, through: game.revision)) ?? [], isDraft: draft)
    }
}

extension ProfileCatalog {
    /// Validate history separately so old catalog versions and developer drafts can still run.
    public func history(for appID: String, through revision: Int) throws -> [ProfileHistory.Entry] {
        try GameProfile.validateAppID(appID)
        let file = root.appending(path: "history/\(appID).json")
        guard let data = try? Data(contentsOf: file),
              let entries = try? JSONDecoder().decode([ProfileHistory.Entry].self, from: data),
              entries.first?.revision == revision else {
            throw ProfileError("Add release notes for \(appID) revision \(revision) in history/\(appID).json.")
        }
        var previous: ProfileHistory.Entry?
        for entry in entries {
            guard entry.revision > 0, entry.date.count == 10, entry.published != nil,
                  !entry.changes.isEmpty, entry.changes.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
                  previous.map({ $0.revision > entry.revision && $0.date >= entry.date }) ?? true else {
                throw ProfileError("Check history/\(appID).json. List dated revisions newest first with at least one change each.")
            }
            previous = entry
        }
        return entries
    }
}
