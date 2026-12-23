import Foundation

/// The exact bytes involved in patching one engine's ntdll: nothing is applied or accepted unless every hash matches.
public struct NtdllPin: Sendable, Equatable {
    public let arch: String
    public let cleanSHA256: String
    public let detourFile: String
    public let detourSHA256: String
    public let patchedSHA256: String
}

public enum NtdllPatchError: Error, CustomStringConvertible {
    case unknownEngine(arch: String, sha256: String)
    case resultMismatch(arch: String, expected: String, actual: String)

    public var description: String {
        switch self {
        case let .unknownEngine(arch, sha256):
            return "Tannin has no patch for this Wine build’s \(arch) ntdll (\(sha256))."
        case let .resultMismatch(arch, expected, actual):
            return "The patched \(arch) ntdll is \(actual), expected \(expected). Nothing was installed."
        }
    }
}

/// Makes the copy of ntdll that hands a game's Steam client calls to the Steam bridge.
/// The detours were derived with NotProton's tools (see Tools/ntdll-patch/UPSTREAM.md) and Homebrew mingw-w64
/// (GCC 16.2.0): on 2026-11-17 and 18 for winecx 4.8.3 and 4.7.3, and on 2026-12-05 for 4.8.11 and 4.9.0.
/// At run time the patch is applied from `NtdllRecipe`, in Swift.
public struct NtdllPatch: Sendable {
    public let paths: Paths
    public let spec: EngineSpec

    /// The pins for one engine release, e.g. "4.8.11". Empty for a release Tannin has no patch for.
    public static func pins(version: String) -> [NtdllPin] { pinsByVersion[version] ?? [] }

    /// The pins for the release of this engine that Tannin installs now.
    public static func pins(for spec: EngineSpec) -> [NtdllPin] { pins(version: spec.version) }

    /// The pins for the release of this engine that is on this Mac, which can be an earlier one.
    public var pins: [NtdllPin] { Self.pins(version: spec.versionOnDisk(paths)) }

    static let pinsByVersion: [String: [NtdllPin]] = [
        "4.9.1": pins1123Current, "4.9.0": pins1123, "4.8.11": pins1119, "4.8.3": pins1119Earlier, "4.7.3": pins1117, "4.7.4": pins1117Current,
    ]

    /// winecx 4.9.0 (Wine 11.23). Its 32-bit ntdll has no room for the detour, so the patch adds a section for
    /// it and that file grows; see `NtdllRecipe.grownSize`.
    static let pins1123: [NtdllPin] = [
        NtdllPin(arch: "x86_64",
                 cleanSHA256: "a444ced659a870557bf167dda8704f566cdc2a8c676657232e56e7bb8d7fb534",
                 detourFile: "detour2-winecx-4.9.0.bin",
                 detourSHA256: "bafb31879a0a1e3483e160308c6bd0c24d3102717377dbf030d40ecf608df55d",
                 patchedSHA256: "03c22b684917d248f696e3c9cec1ca41085fd039c53ab178716722a57410c910"),
        NtdllPin(arch: "i386",
                 cleanSHA256: "65e02a40cb24f6111d97d15b725440b4370c7b4f1803b588520dfdb46a38ef62",
                 detourFile: "detour32-winecx-4.9.0.bin",
                 detourSHA256: "58ea2f3b6a0ad045fe5690d6ae8927be5c999ad79ab4ba36c5f71be0879f92e0",
                 patchedSHA256: "f708e6e7b3699c8f2b972687652d5b301fa8336c548219677e91783cd9462704"),
    ]

    /// 4.9.1 changes only the PE timestamp and checksum on both architectures.
    static let pins1123Current: [NtdllPin] = [
        NtdllPin(arch: "x86_64",
                 cleanSHA256: "c5dac2f402892ef91c81532f91b9062cd75f8f2d820611988572d880f2216763",
                 detourFile: "detour2-winecx-4.9.0.bin",
                 detourSHA256: "bafb31879a0a1e3483e160308c6bd0c24d3102717377dbf030d40ecf608df55d",
                 patchedSHA256: "71bae8314e5e58889aa9dcfa1eef61e92c9e94f0f11f5936fa2ce4730c686687"),
        NtdllPin(arch: "i386",
                 cleanSHA256: "09136db61e0619edb05affdcba3bc83fbd6a7ff767771885d975e952ab70d56d",
                 detourFile: "detour32-winecx-4.9.0.bin",
                 detourSHA256: "58ea2f3b6a0ad045fe5690d6ae8927be5c999ad79ab4ba36c5f71be0879f92e0",
                 patchedSHA256: "c13011210c17f3aec7bcdac45261bffe5f757812cac7dedad71de95920864319"),
    ]

    /// winecx 4.8.11 (Wine 11.19). The hook and every address are where 4.8.3 has them, so the two detours are
    /// byte for byte 4.8.3's; only the files they go into differ.
    static let pins1119: [NtdllPin] = [
        NtdllPin(arch: "x86_64",
                 cleanSHA256: "28beb285569b3c1b0e446f03304c90fa9a029849d4c11fe6ff5539d35634f09c",
                 detourFile: "detour2-winecx-4.8.11.bin",
                 detourSHA256: "6a897274f0eba3768cc91fb36a89b65ffa58058ff59c0f0150dff9c1dc409bf6",
                 patchedSHA256: "384510c3b8bcacdc1e2209e1169817af92f7ebcc390f9f2e6431431ac0c2a0bc"),
        NtdllPin(arch: "i386",
                 cleanSHA256: "e6778dc8858b8e714654f7a6b718b5e6a39068ebe5214881ef23270be83ca17d",
                 detourFile: "detour32-winecx-4.8.11.bin",
                 detourSHA256: "e22e92dec742b6b6b52d0bc10aea18c8fd1a73ecb508f83e57c1b80ec857de4c",
                 patchedSHA256: "dec62ff453ad4e7867126ef9d5e537557efdd164785f9ee2cf10a87773a843c3"),
    ]

    /// winecx 4.7.3 (Wine 11.17). The 64-bit detour is byte for byte the one Bridgeplay publishes for this engine.
    static let pins1117: [NtdllPin] = [
        NtdllPin(arch: "x86_64",
                 cleanSHA256: "8b32c9f6f71b4f15fcaccb19b0f2adab9391ae73ad539cae9e136f8ee7d24128",
                 detourFile: "detour2-winecx-4.7.3.bin",
                 detourSHA256: "e1bbd185b19de3e23d627ae3a8bf25ed1b767bff5690102c5312a5ed3813e736",
                 patchedSHA256: "4573d521671a48212670e7543aa9ebf0921e383dada69477f677f435df2bef5a"),
        NtdllPin(arch: "i386",
                 cleanSHA256: "cc8a9035cea0e26c5d333ef220f1becefc27ae44d2cdcdaea3278e8739d26fd9",
                 detourFile: "detour32-winecx-4.7.3.bin",
                 detourSHA256: "085df281ffe81c2803f44dd30df885248e5510c8560f0f20a5ae36e8446f7559",
                 patchedSHA256: "628d08854dc42009f63dc489005c2a49a3f1fe4c6a949dc1ac505915004e5b70"),
    ]

    /// 4.7.4 changes only the PE timestamp and checksum on both architectures.
    static let pins1117Current: [NtdllPin] = [
        NtdllPin(arch: "x86_64",
                 cleanSHA256: "decc1143becd4f77ff64c178fd2fb82b3e9f03c59135e5f403329a3f8fa544c6",
                 detourFile: "detour2-winecx-4.7.3.bin",
                 detourSHA256: "e1bbd185b19de3e23d627ae3a8bf25ed1b767bff5690102c5312a5ed3813e736",
                 patchedSHA256: "5252615a69baadd8ece334a075f048099e66d088dcc5a59d3c42152e000902fb"),
        NtdllPin(arch: "i386",
                 cleanSHA256: "8602912d6fa25ee5ba8af50adcd8c99da2e0082e419b8e38bc8119c245e198e2",
                 detourFile: "detour32-winecx-4.7.3.bin",
                 detourSHA256: "085df281ffe81c2803f44dd30df885248e5510c8560f0f20a5ae36e8446f7559",
                 patchedSHA256: "23b935adac27e66907560fb79b2dd2366f17acf4c62afa437640a24b3f212749"),
    ]

    /// winecx 4.8.3 (Wine 11.19), which Tannin up to 0.7 installed. Kept so that such an install goes on working
    /// until "Update Steam Play" moves it to 4.8.11.
    static let pins1119Earlier: [NtdllPin] = [
        NtdllPin(arch: "x86_64",
                 cleanSHA256: "53692da95fb6fac94f320ba11378c07dad37ea9dc3a99237a36882c885ae1ed8",
                 detourFile: "detour2-winecx-4.8.3.bin",
                 detourSHA256: "6a897274f0eba3768cc91fb36a89b65ffa58058ff59c0f0150dff9c1dc409bf6",
                 patchedSHA256: "77ab70fe288d96d3f505912b9275ad798a649b5df9321193fafdb5da17daefaa"),
        NtdllPin(arch: "i386",
                 cleanSHA256: "404264bcb910ca81fd4832e14c2bb8a8a808742fad562ff18df7476575e26473",
                 detourFile: "detour32-winecx-4.8.3.bin",
                 detourSHA256: "e22e92dec742b6b6b52d0bc10aea18c8fd1a73ecb508f83e57c1b80ec857de4c",
                 patchedSHA256: "5d515cf480c596b43e61726a745a1af261228ee95a996c6b9c18a7c078c9212e"),
    ]

    public init(paths: Paths = .live, spec: EngineSpec) {
        self.paths = paths
        self.spec = spec
    }

    public func output(arch: String) -> URL {
        Self.folder(paths: paths, version: spec.versionOnDisk(paths)).appending(path: "\(arch)-windows/ntdll.dll")
    }

    /// Where the patched copies for one engine release are kept.
    static func folder(paths: Paths, version: String) -> URL { paths.engines.appending(path: "patched-\(version)") }

    /// Returns a verified patched ntdll for this architecture, making it if needed.
    public func patched(arch: String) throws -> URL {
        let fm = FileManager.default
        let clean = Engine(paths: paths, spec: spec).wine.appending(path: "lib/wine/\(arch)-windows/ntdll.dll")
        let cleanHash = try Hashing.sha256(of: clean)
        guard let recipe = NtdllRecipe.all.first(where: { $0.arch == arch && $0.cleanSHA256 == cleanHash }) else {
            throw NtdllPatchError.unknownEngine(arch: arch, sha256: cleanHash)
        }

        let out = output(arch: arch)
        if fm.fileExists(atPath: out.path), try Hashing.sha256(of: out) == recipe.patchedSHA256 { return out }

        try fm.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = out.appendingPathExtension("tmp")
        try? fm.removeItem(at: temporary)
        try recipe.apply(to: try Data(contentsOf: clean)).write(to: temporary)

        let actual = try Hashing.sha256(of: temporary)
        guard actual == recipe.patchedSHA256 else {
            try? fm.removeItem(at: temporary)
            throw NtdllPatchError.resultMismatch(arch: arch, expected: recipe.patchedSHA256, actual: actual)
        }
        try? fm.removeItem(at: out)
        try fm.moveItem(at: temporary, to: out)
        return out
    }
}
