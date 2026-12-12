import Darwin
import Foundation

public struct RendererReview: Sendable, Equatable {
    public let source: URL
    public let proposed: String
    public let installed: String?
    public let engines: [EngineSpec]

    public init(source: URL, proposed: String, installed: String?, engines: [EngineSpec]) {
        self.source = source
        self.proposed = proposed
        self.installed = installed
        self.engines = engines
    }
}

extension EngineStore {
    public func checkD3DMetal(from source: URL) throws -> RendererReview {
        let engines = installed()
        guard !engines.isEmpty else { throw GPTKError.runnerMissing }
        let version = try GPTK(paths: paths).verifiedVersion(from: source)
        guard engines == installed() else { throw EngineStoreError.reviewChanged }
        return RendererReview(source: source, proposed: version, installed: d3dMetal()?.version, engines: engines)
    }

    /// Snapshot only Tannin's own renderer files, including shared layer descriptors.
    /// Copy-on-write clones preserve the existing installation throughout import and linking.
    func changingRenderer<T>(_ operation: () throws -> T) throws -> T {
        guard !gameIsRunning() else { throw EngineStoreError.gameRunning }
        var files = [paths.gptk, paths.installRecord]
        for spec in installed() {
            let layer = LayerStore(paths: paths, spec: spec)
            files += [Runner(paths: paths, spec: spec).root, layer.root, layer.variantsFile, layer.pluginsFile]
        }
        let fm = FileManager.default
        let folder = paths.tannin.appending(path: ".renderer-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var keepRecovery = false
        defer { if !keepRecovery { try? fm.removeItem(at: folder) } }
        var rollback = [(original: URL, copy: URL?)]()
        for (index, original) in files.enumerated() {
            let copy = folder.appending(path: String(index))
            if fm.fileExists(atPath: original.path) {
                try Shell.check("/bin/cp", ["-c", "-R", original.path, copy.path])
                rollback.append((original, copy))
            } else {
                rollback.append((original, nil))
            }
        }
        guard !gameIsRunning() else { throw EngineStoreError.gameRunning }
        try GameActivity.current(paths: paths).requireIdle()
        do {
            return try operation()
        } catch {
            for (old, saved) in rollback.reversed() {
                do {
                    if let saved {
                        if fm.fileExists(atPath: old.path) {
                            guard renameatx_np(AT_FDCWD, saved.path, AT_FDCWD, old.path, UInt32(RENAME_SWAP)) == 0
                            else { throw POSIXError(.EIO) }
                        } else {
                            try fm.moveItem(at: saved, to: old)
                        }
                    } else if fm.fileExists(atPath: old.path) {
                        try fm.moveItem(at: old, to: folder.appending(path: UUID().uuidString))
                    }
                } catch {
                    keepRecovery = true
                }
            }
            if keepRecovery { throw RendererRecoveryError(folder: folder) }
            throw error
        }
    }
}

private struct RendererRecoveryError: Error, CustomStringConvertible {
    let folder: URL
    var description: String { "Tannin couldn’t fully restore D3DMetal. Recovery files are in \(folder.path)." }
}
