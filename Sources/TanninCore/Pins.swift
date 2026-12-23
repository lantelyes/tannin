import Foundation

/// A download Tannin is willing to use: where it comes from and exactly what it must hash to.
public struct Pin: Sendable, Hashable {
    public let name: String
    public let urls: [String]
    public let sha256: String
    public let size: Int64?

    public init(name: String, urls: [String], sha256: String, size: Int64? = nil) {
        self.name = name
        self.urls = urls
        self.sha256 = sha256
        self.size = size
    }
}

/// One file taken out of a Valve package and placed in the bridge folder.
public struct ValveFile: Sendable, Equatable {
    public let destination: String
    public let package: String
    public let pathInPackage: String
    public let sha256: String
}

public enum Pins {
    /// Wine 11.23 with the CrossOver 26.3 changes, built by public CI. What setup installs on a new Mac.
    public static let engine1123 = Pin(
        name: "winecx-gptk-4.9.1-Libraries.tar.gz",
        urls: ["https://github.com/dappermint/winecx-gptk/releases/download/runtime-v4.9.1/Libraries.tar.gz"],
        sha256: "edadb16265bd07547b6c470a86d3b1f6b9c7c9f7c046417e2c91dcf97bb0f3ed",
        size: 482_494_327
    )

    /// Wine 11.19 with the CrossOver 26.3 changes. Build 4.8.11 took the place of 4.8.3, which Tannin up to 0.7
    /// installed: the same Wine and CrossOver sources with seven more fixes.
    public static let engine1119 = Pin(
        name: "winecx-gptk-4.8.11-Libraries.tar.gz",
        urls: ["https://github.com/frankea/winecx-gptk/releases/download/runtime-v4.8.11/Libraries.tar.gz"],
        sha256: "3eaf9e3679942b614ad7360ee99edbdb4fd4e053653d1adefa680b3d4307b852",
        size: 479_018_320
    )

    /// CrossOver sources on Wine 11.17, the oldest version on offer.
    public static let engine1117 = Pin(
        name: "winecx-gptk-4.7.4-Libraries.tar.gz",
        urls: ["https://github.com/dappermint/winecx-gptk/releases/download/runtime-v4.7.4/Libraries.tar.gz"],
        sha256: "618c18dbcf4835438956024047fa4ab0a55ea0e0760ba59228e1a1ac6e180497",
        size: 461_979_260
    )

    /// Mesa's KosmicKrisp driver and Khronos's Vulkan loader, built for x86_64 so that Wine can load them under
    /// Rosetta. Neither project publishes such a build. This one is Mesa commit 681b4df with the
    /// `fillModeNonSolid` patch from winecx-gptk, which DXVK 3 needs; the recipe is in the same repository.
    public static let kosmicKrisp = Pin(
        name: "windoof-kosmickrisp-kk27.0.0-devel-681b4df-1-x86_64.tar.xz",
        urls: ["https://github.com/mkloubert/windoof-wine/releases/download/kk27.0.0-devel-681b4df-1/windoof-kosmickrisp-kk27.0.0-devel-681b4df-1-x86_64.tar.xz"],
        sha256: "fa747fe786fec6482e7e268207d6def6ea7b12019ebf8fa4dff958c3e2acfa35",
        size: 2_029_204
    )

    /// DXVK's own release, for use with KosmicKrisp only. It does not run on MoltenVK.
    public static let kosmicKrispDXVK = Pin(
        name: "dxvk-3.1.1.tar.gz",
        urls: ["https://github.com/doitsujin/dxvk/releases/download/v3.1.1/dxvk-3.1.1.tar.gz"],
        sha256: "40565b4a724aadc4433fa4e010b4b23916d9b1f1baeee64e17186db94f54e608",
        size: 18_041_512
    )

    /// The name an engine download is kept under, which is also how an earlier build's download is found again.
    public static func engineDownloadName(version: String) -> String { "winecx-gptk-\(version)-Libraries.tar.gz" }

    /// NotProton release: Steam add-on, Steam bridge, signatures, helpers.
    public static let notProton = Pin(
        name: notProtonDownloadName(version: notProtonVersion),
        urls: ["https://github.com/NotProtonNot/NotProton/releases/download/v1.3.2/NotProton.zip"],
        sha256: "56c8effa916fe5a733a0b94d175ca5974fbc562dfc34e7b78774c3c2faa65b05",
        size: 73_895_500
    )
    public static let notProtonVersion = "1.3.2"
    /// The release every Tannin up to 0.7 installed. An install with no note of its version is on this one.
    public static let notProtonEarlierVersion = "1.2.6"
    public static func notProtonDownloadName(version: String) -> String { "NotProton-\(version).zip" }
    public static let notProtonPayloadPath =
        "NotProton.app/Contents/Resources/NotProtonApp_NotProtonApp.bundle/Contents/Resources/payload"

    // Valve's own files, from Valve's CDN. Hashes copied from NotProton's `valve-packages.manifest`, which is
    // the same in every release from v1.2.6 to v1.3.2.
    private static let valveBases = [
        "https://client-update.akamai.steamstatic.com",
        "https://steamcdn-a.akamaihd.net/client",
        "https://media.steampowered.com/client",
    ]
    private static func valve(_ file: String, _ sha256: String, size: Int64? = nil) -> Pin {
        Pin(name: file, urls: valveBases.map { "\($0)/\(file)" }, sha256: sha256, size: size)
    }

    // The sizes are those of the files these hashes belong to, so setup can say how much is left to download.
    public static let valveLinux = valve(
        "bins_misc_ubuntu12.zip.3f92810725ee673827371a0470cd4f8c7ea8cfae",
        "026b984726c728bbf81ae3ba16623bcd96e2bf837a859c235acf0ee279d940fd",
        size: 37_703_386
    )
    public static let valveWin64 = valve(
        "bins_win64.zip.36f5d9202e79ab2aa3e3c5902e84bbd799d31fc0",
        "93f5b6bea0267fd85dc8cc823fdab5c5fb55d7f3a1deab0598acefef0e133bce",
        size: 63_700_191
    )
    /// A pristine, Valve-signed Steam.app, used to undo the add-on.
    public static let steamBundle = valve(
        "appdmg_osx.zip.984652b88a9737e3f4e77c656d9ffa67d5042c2c",
        "8bf4ce8b4bcbc50f642988c955559f605e7a877372116e7a2b3fd1355004bedb"
    )

    public static let valveFiles: [ValveFile] = [
        ValveFile(destination: "legacycompat/Steam.dll", package: "linux", pathInPackage: "legacycompat/Steam.dll",
                  sha256: "b2000e57123e99bbbe26aaec40cfaf09a4df93959c5148f0db571ed2e3401102"),
        ValveFile(destination: "legacycompat/SteamService.exe", package: "linux", pathInPackage: "legacycompat/SteamService.exe",
                  sha256: "a12c6c9ed617bf7c804227cb494666487c9d185daf61940af498980f6937387e"),
        ValveFile(destination: "legacycompat/iscriptevaluator.exe", package: "linux", pathInPackage: "legacycompat/iscriptevaluator.exe",
                  sha256: "bafaae73e3763522917d34681b77120c29bef7dd3801c34e8cc8d5e92a78eeeb"),
        ValveFile(destination: "legacycompat/steamclient.dll", package: "linux", pathInPackage: "legacycompat/steamclient.dll",
                  sha256: "e9e961c914a418b6a3c597822bdc920bdea62c842ff42de23dc306331da563f8"),
        ValveFile(destination: "legacycompat/steamclient64.dll", package: "linux", pathInPackage: "steamclient64.dll",
                  sha256: "caba4826aa3501039d095aee1843a6bfb270fb43a3ab4455b2d6733223579fee"),
        ValveFile(destination: "legacycompat/GameOverlayRenderer64.dll", package: "linux", pathInPackage: "GameOverlayRenderer64.dll",
                  sha256: "59057f983ae6f02b7eb2495bf65e0430129dd81dff8d9628c764bd1a07e23fee"),
        ValveFile(destination: "steamclient.dll", package: "linux", pathInPackage: "legacycompat/steamclient.dll",
                  sha256: "e9e961c914a418b6a3c597822bdc920bdea62c842ff42de23dc306331da563f8"),
        ValveFile(destination: "steamclient64.dll", package: "linux", pathInPackage: "steamclient64.dll",
                  sha256: "caba4826aa3501039d095aee1843a6bfb270fb43a3ab4455b2d6733223579fee"),
        ValveFile(destination: "tier0_s64.dll", package: "win64", pathInPackage: "tier0_s64.dll",
                  sha256: "30f7bb8d9b86006852493c26124ba253bd9e7ffd40a8b3c7254f86a9032c3be3"),
        ValveFile(destination: "vstdlib_s64.dll", package: "win64", pathInPackage: "vstdlib_s64.dll",
                  sha256: "99efb4c2ad47f90c803b5ee0bd6424916b28facb9fa2568845b1b1f58a36062a"),
    ]

    /// Valve's signing identity, checked before a restored Steam.app is trusted.
    public static let valveTeamID = "MXGJJ98X76"
    public static let steamBundleID = "com.valvesoftware.steam"

    /// The newest Steam client build Tannin has been tried with. A newer one usually works; the Steam Play page
    /// says so when Steam has moved past it.
    public static let steamTriedBuild = "1794536281"

    /// Every pin, for sanity tests.
    public static let all: [Pin] = [engine1123, engine1119, engine1117, notProton, valveLinux, valveWin64, steamBundle]
}
