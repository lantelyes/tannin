# Findings

What has actually been run on this Mac, as opposed to read in someone else's source.

Machine: M2 Max, 32 GB, macOS 27.2.1, Rosetta 2 installed.

## 2026-11-17: clean slate

- Stopped Bourbon's Windows `steam.exe` (the only Wine process running).
- Moved to the Trash: `/Applications/CrossOver.app`, `~/Library/Application Support/CrossOver`,
  `/Applications/NotProton.app`, `~/Library/Application Support/notproton`.
- NotProton's `--remove-everything` was deliberately not run. NotProton had installed nothing (Steam untouched,
  its support folder held only `app.log`), and that uninstaller re-signs and then replaces Steam.app.
- `~/Library/Application Support/notproton` and `.../NotProton` are the same folder: the volume is case-insensitive.
- Steam.app afterwards: `Identifier=com.valvesoftware.steam`, `TeamIdentifier=MXGJJ98X76`, `codesign --verify --strict`
  passes, no `DYLD_INSERT_LIBRARIES` in `LSEnvironment`. Steam client build on disk: 1788652215.
- A Finder "move to Trash" request from the terminal hung waiting on a macOS prompt; a plain move into `~/.Trash` worked.

## 2026-11-17: engine, bridge patch, kit, runner (Steam not touched)

- **Engine.** `frankea/winecx-gptk` `runtime-v4.8.3` downloaded and matched its pinned SHA-256
  (`08ffabd7…8818`, 479,015,992 bytes). Unpacked layout is as expected. It runs under Rosetta and reports
  `wine-11.19`. The loader is not code-signed at all, so there is no hardened runtime to block library injection.
  The engine ships its own `lsteamclient.dll`/`.so`; the runner replaces them with NotProton's.
- **ntdll patch on Wine 11.19.** NotProton v1.2.6's `resolve.py` found the hook in both files without changes
  ("not a pinned build", but it resolves by pattern):
  - x86_64: clean `53692da9…1ed8`, hook RVA `0x64f06`, detour 832 bytes in section padding at `0x9d920`,
    patched `77ab70fe…efaa`.
  - i386: clean `404264bc…6473`, hook RVA `0x62810`, detour 1376 bytes at `0x9b410`, patched `712c793e…6475`.
  - Re-running `resolve.py` on the patched x86_64 file shows the hook as `jmp 0x9d920`. File sizes are unchanged;
    723 and 1230 bytes differ.
  - Built with Homebrew mingw-w64 14.0.0_3 (GCC 16.2.0). The linker prints "stripping non-representable symbol"
    for the four absolute addresses; the output is still produced.
  - This is a static check only. Whether the detour does its job is not known until a Steamworks game runs.
- **Kit.** NotProton 1.2.6 zip matched its pin (`595e6d62…188a`). Its payload holds `notproton.dylib`, `bridge/`,
  `overlay-shim.dylib`, `iconmaker`, `appinfo`, `run`, `fonts/`, `signatures/` (three files: 1788400362, 1789086785,
  1790904859). Both Valve packages and all ten Valve files matched their pins.
- **Runner.** Assembled at `~/Library/Application Support/notproton/runners/crossover-tannin-1/CrossOver` as an APFS
  clone. `tannin runner verify` passes everything except D3DMetal (no toolkit imported yet).
- **Boot test.** With the patched ntdll in place, `wineboot --init` in a throwaway prefix exited 0 and
  `wine cmd /c ver` printed `Microsoft Windows 10.0.19045`. The prefix's `system32/ntdll.dll` is the patched file.
  So the patch does not break normal process start-up.
- **Launch script facts confirmed from the real payload:** runner root is
  `runners/crossover-<build>/CrossOver`; `WINEMSYNC` defaults to 0 unless a defaults file sets it, so Tannin writes
  `defaults-override-tannin-1-rosetta` with `WINEMSYNC=1`.

## 2026-11-17: D3DMetal 4.0 beta 3 on the Wine 11.19 runner (no Steam involved)

- **The download.** `Game_Porting_Toolkit_4.0_beta_3.dmg` is an outer image; the evaluation environment is an inner
  image, "Evaluation environment for Windows games 4.0 beta 3.dmg", holding `redist/lib/{external,wine}`.
  `D3DMetal.framework` reports `CFBundleShortVersionString = 4.0b3` and passes
  `codesign -v -R='anchor apple generic and identifier "com.apple.D3DMetal"'`.
- **Layout.** The Unix halves in `wine/x86_64-unix` are relative symlinks to `../../external/libd3dshared.dylib`
  (`d3d10`, `d3d11`, `d3d12`, `d3d12core`, `dxgi`, `nvapi64`, `nvngx-on-metalfx`). Apple's Read Me says to `ditto`
  `redist/lib/` over the Wine `lib/` folder, which is what `tannin gptk import` does. Wine's own `d3d10/11/12`,
  `d3d12core` and `dxgi` DLLs (DXMT-based in this engine) are kept in `lib/tannin-stock` so it can be undone.
- **It runs.** `Tools/smoke/d3d12smoke.c`, a small Direct3D 12 program built with mingw, on the runner with
  `CX_APPLEGPTK_LIBD3DSHARED_PATH` and `CX_ACTIVE_GRAPHICS_BACKEND=d3dmetal` set:
  - `CreateDXGIFactory1` and `D3D12CreateDevice` both return 0.
  - Adapter: "AMD Compatibility Mode" (vendor 0x1002, device 0x66af, 25559 MB), which is how D3DMetal presents itself.
  - Maximum feature level 0xc200 (12_2).
  - Ray tracing tier reads 0 with and without `D3DM_SUPPORT_DXR=1`. Not understood yet; to be checked in a real game.
  - stderr carries one Apple Neural Engine "Bad argument" message; the program still exits 0.
- **Permission.** `tannin doctor --probe-steam` reports the terminal is not yet allowed to change Steam.app
  (App Management has not been granted). Steam.app is unchanged and still Valve-signed.

## 2026-11-17: Steam Play added to Steam (build 1794536281)

- **Steam update.** Started unmodified, Steam downloaded a 246 MB update and applied it on its own restart:
  build 1788652215 to 1794536281. It switched package variant ("macos-signed-2"), leaving the old
  `steam_client_signed_osx.manifest` behind, so the installed build is the highest version among the manifests,
  not the one in any single file.
- **App Management.** After the user allowed the terminal app and restarted it, `tannin doctor --probe-steam`
  reports "Allowed".
- **`tannin steam enable --yes` worked first time.** Afterwards Steam.app is ad-hoc signed
  (`flags=0x2(adhoc)`, `codesign --verify --strict` passes), `notproton.dylib` is in `Contents/MacOS`, and
  `LSEnvironment` holds the two added keys next to the original `LC_ALL`. The original Info.plist is in
  `~/Library/Application Support/Tannin/Backups/`.
- **The add-on loads on this Steam build.** `notproton.log`, seconds after Steam started:
  - `sigdb: loaded 25 signatures from …/1790904859.json`
  - `resolver: steamclient.dylib 18/18 signatures resolved, 3/3 optional`
  - `install_thread: ready, 13/13 hooks installed`; `steamui.dylib ready, 3/3 hooks installed`
  - `wrote 5 file(s) to …/compatibilitytools.d/notproton-tannin`, then "already registered from disk"
  - One error line: `webui: no room left to serve NotProton.OpenPrefixLog#1`. Effect unknown so far.
- **Update freeze** turned on afterwards (`tannin steam freeze on`).
- D3DMetal also starts without `CX_ACTIVE_GRAPHICS_BACKEND=d3dmetal` set (same smoke-test output), so a first
  game run needs no launch options.

## 2026-11-17: first game, LEGO Builder's Journey (appid 1544360)

**The user reports it "worked fully".** Installed and started from its own entry in the native Steam library.

- **Install.** With the add-on active the library page offered Install. Steam downloaded the Windows build:
  1,046,505,616 bytes downloaded, 4,322,970,119 on disk, `StateFlags 4`. No tool mapping was set by hand; the
  add-on gives a Windows-only game the first listed tool.
- **First Play.** The launch script built the prefix template (Wine showed its "Wine Mono Installer" download
  dialog once; this engine does not bundle Mono), cloned the prefix, staged the bridge into
  `pfx/drive_c/Program Files (x86)/Steam`, cloned the runner into `notproton/launchers/1544360/runner`, and started
  `steam.exe` (the bridge's helper), which started `Builder's Journey.exe`. About two minutes from Play to the game
  process on this first run.
- **Running.** The game process sat near 90% CPU with about 1.3 GB resident. Its log shows
  `overlay_shim ensure_mtl4_queue_hooks: AGXG14XFamilyCommandQueue_mtlnext` and a `WineMetalLayer` in BGRA8Unorm,
  i.e. frames presented through Metal 4.
- **D3DMetal was the graphics layer.** A D3DMetal shader cache appeared at
  `$(getconf DARWIN_USER_CACHE_DIR)d3dm/Builder's Journey.exe/shaders.cache/MTLGPUFamilyApple8_0`.
- **Exit.** `game exited status=0`, `session health: healthy`, prefix killed, no Wine processes left behind.
  Steam recorded the session (`LastPlayed` updated).
- **Launch options:** none were set. `WINEMSYNC=1` came from Tannin's defaults file, as the log states.
- **Log noise that did not matter:** `winebth` driver failed to load; during template creation, two
  `Unhandled exception c0000005` lines and `Failed to start RpcSs service`; one Apple Neural Engine message.

Not verified: Steam overlay, achievements and cloud saves (the bridge's job); ray tracing and DLSS options in
the game; whether Mono's download can be avoided or pre-seeded.

## 2026-11-17: undo and redo

- **`tannin steam disable --yes`** downloaded Valve's `appdmg_osx.zip` (pinned hash matched), checked the Steam.app
  inside it (`TeamIdentifier=MXGJJ98X76`, `Identifier=com.valvesoftware.steam`, `codesign --verify --strict` passes)
  and swapped it in. The modified bundle was kept at
  `~/Library/Application Support/Tannin/Backups/Steam.app.replaced-2026-11-17T164621Z`. The update freeze was removed.
- Afterwards: Valve-signed, hardened runtime flag back (`flags=0x10000(runtime)`), no `notproton.dylib`,
  `LSEnvironment` back to just `LC_ALL`. Game files and the game's prefix were untouched.
- **Stock Steam started normally**: no new lines in the add-on's log, bootstrapper reports "No update necessary:
  current version 6.1, package version 6.1".
- **`tannin steam enable --yes` again**, freeze on, Steam restarted: 18/18 signatures resolved, 13/13 hooks installed,
  as before.

The mechanism milestones (M1 to M7) are all met. Current state: Steam Play on, updates frozen.

## 2026-11-17: the "Wine Mono Installer" dialog was Tannin's fault (32-bit ntdll detour)

The user asked whether the first-launch Mono download could be avoided. It should never have appeared.

- The engine already bundles Wine Mono 11.3.0 as a shared install (`share/wine/mono/wine-mono-11.3.0`, 225 MB).
  On a fresh prefix Wine only has to install its small support package from there.
- **Untouched engine:** fresh `wineboot --init`: no access violations, no Mono errors, no dialog.
- **Runner with both ntdll files patched:** the same boot logs three `Unhandled exception code c0000005 … addr
  0x7bfab4c2`, then `REMOVEUSERINSTALLS returned 1627` and `install_wine_mono MsiInstallProduct failed, err=1627`.
  Wine then falls back to downloading the full Mono MSI, which is the dialog.
- **Runner with only the 64-bit ntdll patched:** no access violations, no Mono errors.
- So the **i386 detour crashes 32-bit programs on this engine.** `0x7bfab4c2 - 0x9b410` (the detour's RVA) is
  `0x7bf100b2`: the crash is 0xb2 into the detour with 32-bit ntdll loaded at 0x7bf10000, not at the 0x7bc00000 the
  detour's fixed addresses assume. That last step is inference from the arithmetic, not a debugger trace.
- **Fix:** `Runner.patchedArchitectures = ["x86_64"]`. The 32-bit ntdll stays as the engine ships it and no i386
  copy is staged, so the launch script skips its i386 comparison.
- **Cost:** 32-bit games start, but get no Steam bridge until a relocation-safe 32-bit detour exists.
- This also explains the two `c0000005` lines and "Failed to start RpcSs service" seen in the first game run's
  template build. The game ran anyway because it is 64-bit.
- The Mono MSI Wine downloaded (`~/.cache/wine/wine-mono-11.3.0-x86.msi`, sha256 `df2dfc16…18d3`) matches the hash
  embedded in this Wine's own installer code.
- Not yet re-tested through Steam: the next Play will rebuild the prefix template (the ntdll changed) and should
  show no dialog.

## Bridgeplay baseline

Not run yet. Waiting on the Game Porting Toolkit disk image and the user at the keyboard.

## 2026-11-18: the app (first version)

`Tannin.app` is built by `scripts/bundle.sh` from the `TanninApp` target and reads live state through `TanninCore`.

- **Screens that exist and show real data from this Mac:** Overview (status sentence, This Mac, Windows games),
  Games, per-game settings (presets, switches, "Changed" markers, launch-options preview, Save), Engine (Steam Play
  on/off with Remove, update freeze, Wine engine, D3DMetal with Replace, Steam bridge), Logs (filter, search,
  "Copy Details for a Bug Report"), the "Add Steam Play to Steam?" sheet, a Settings window with the menu bar
  switch, and the menu bar item.
- **Checked by looking at them:** the app can write images of its own screens (`TANNIN_SNAPSHOT_DIR=<folder>`),
  which needs no screen-recording permission. Overview, game settings, Engine, Logs and the sheet were viewed in
  light and dark; they follow the approved Cellar layout in ink and amber. The icon is the polyphenol ring.
- **Not exercised yet from the app:** Save, Add/Remove Steam Play, the freeze switch and Replace all call the same
  core functions the CLI used successfully, but nobody has clicked them in the app yet.
- **Not built yet:** the first-run setup checklist with download progress (the CLI does setup today), games that
  are not installed, the unsupported-game state, engine update checks, notifications, launch at login.
- The game settings screen shows only D3DMetal as the graphics layer, because that is the only one wired up.

## 2026-11-18: the app rebuilt in the Source List design

The first version's look was rejected as not Mac-native. The user chose option 2, "Source List", with the blue
accent, from the design canvas. `Sources/TanninApp` was rebuilt from system controls
only; the section above describes an app that no longer exists.

**What the core gained**

- **Steam's library, read from Steam's own files.** `appcache/appinfo.vdf` on this Mac is format 29 (magic
  `0x07564429`, 716 apps). `tannin game list --all` gives 1 installed Windows game (LEGO Builder's Journey, 64-bit
  by its PE header) and 102 not installed. "Not installed" means: type "game", no `macos` platform, a folder in
  `appcache/librarycache`, no app manifest. That rule has not been compared with Steam's own library list.
  A game with a Mac build it cannot use (Spec Ops: The Line, 32-bit Mac app) is not listed until it is installed.
- **Artwork.** Steam keeps images either directly in `librarycache/<appid>/` or one folder down under a hash; the
  file names are the same. With both handled, 99 of 102 not-installed games have a banner.
- **Setup without Python.** The x86_64 ntdll patch is three byte runs (9 + 753 + 31 bytes) in
  `NtdllRecipe.swift`. A test applies it to the installed engine's clean ntdll and gets the pinned patched hash
  `77ab70fe…efaa`. `tannin setup` prints the six steps; all six read "done" on this Mac.
  The live runner was not rebuilt with the new code path (it is in use), so `Runner.build` through the recipe has
  been run only in that test, not end to end.
- **Downloads** report progress and can be cancelled, keeping the `.part` file; tested against `file://` pins,
  including resuming a partial file. Not tried against the real 479 MB engine download.

**What the app is now**

- Minimum macOS 26. Sidebar: Windows Games, a collapsed "Not Installed" section with its count, Engine, Logs,
  status at the bottom, search over both game sections. A game's page has its Steam artwork under the toolbar and
  sidebar, Play or Install in Steam, a status line, Preset, and grouped settings. Engine and Logs as drawn. A
  "Set Up Tannin" window with the six steps opens at launch when the engine, toolkit or bridge is missing, and
  from the app menu at any time.
- **Checked by looking at real window captures** (`scripts/snapshots.sh <folder>`, which uses `screencapture`
  and so needs Screen Recording permission for the terminal): the game page with real data, and with prepared
  data the Engine, Logs, empty, not-installed, 32-bit notice, Steam-updated, Add Steam Play sheet and setup
  screens, each in light and dark. The app's own drawing of its window (`cacheDisplay`) cannot render the glass
  sidebar and toolbar, which is why the system capture is used.
- **Differences from the drawings, on purpose:** Graphics Layer is plain text, not a pop-up, because D3DMetal is
  the only choice. "Check for Tannin Update" and the Wine row's "Check for Updates" are not there; the
  Steam-updated note offers Show Logs and Remove Steam Play instead. "Save Changes" appears only when something
  changed. The Game Porting Toolkit cannot be chosen while a download is running.
- **Not exercised yet:** nobody has clicked Play, Install in Steam, Save Changes, the freeze switch, Add or Remove
  Steam Play, Replace, or any setup step in the new app. Whether Steam installs a not-installed game without the
  game first being assigned to Tannin's runner is still unknown. The menu bar item and the Settings window were
  not looked at.

## 2026-11-18: new icon

The ink-and-amber ring no longer fitted the app. The user chose option D, "Hex Play", from the "Icon" page of the
design canvas: a blue six-sided tile with a play triangle on a light tile. `scripts/make-icon.swift` draws it and
`scripts/bundle.sh` builds `AppIcon.icns` from it; the 1024 px drawing was viewed and matches the option. The menu
bar item now uses the same mark as a template image (`MenuBarGlyph.swift`); it has not been looked at in the real
menu bar. The Dark and Tinted appearances on the canvas are not built: they need a layered Icon Composer file,
which is a manual step. With the `.icns` alone, macOS shows the default appearance.

## 2026-11-18: setup run from nothing, and a release zip

- **Setup from a bare home folder now passes as a test** (`TANNIN_E2E_SETUP=1 swift test --filter SetupFromScratch`):
  engine unpacked, NotProton release downloaded from GitHub with progress, Valve files placed, ntdll patched from the
  Swift recipe, runner built and verified, D3DMetal imported and linked. It runs in a temporary home and never
  touches Steam. The engine archive and Valve's packages were borrowed from this Mac's download folder, so the
  479 MB engine download itself was not repeated; the last step, adding Steam Play, is not part of it.
- **A bug that test found:** `Hashing.fileSize` read the size through `URL.resourceValues`, which remembers its answer
  on the URL value. With download progress switched on (the app's path, never the CLI's), a finished 73 MB download
  was measured at a stale 160 to 300 KB, called too short and deleted. Setup from the app could not have got past
  the Steam bridge step. Fixed by asking the file system each time; there is a test for it.
- **Release zip:** `scripts/package.sh` makes `dist/Tannin-0.1.0.zip` (about 1 MB, arm64 only, no bundled libraries).
  The unzipped app's signature verifies. It is ad-hoc signed: this Mac has no Developer ID certificate, so anyone who
  downloads it has to choose Open Anyway in System Settings once. Not tried on a second Mac.

## 2026-11-18: published

- The project is public at https://github.com/lantelyes/tannin, and `v0.1.0` is out as a pre-release with
  `Tannin-0.1.0.zip`. This replaces the earlier "local git only" rule.
- Before the first push the local commits were rewritten to carry GitHub's private email address; names, dates,
  messages and the final tree are unchanged. Checked on GitHub afterwards: every commit shows only that address,
  only `main` and the tag were pushed, and the file list matches.
- The release was downloaded without signing in: the SHA-256 matches, the app unzips with a valid ad-hoc signature,
  and `spctl` rejects it, which is the expected "Open Anyway" case described in the README. Opening the downloaded
  copy by hand, and everything on a second Mac, is still untried.
- The app's bundle identifier is now `io.github.lantelyes.Tannin`.

## 2026-11-18: this Mac reset to a fresh state, by hand

Done so the release can be tried from nothing. There is no reset command yet; these are the steps a future
"Reset" in Tannin has to cover.

1. The games were uninstalled in Steam itself while Steam Play was still on (`steam://uninstall/<appid>` opens
   Steam's own dialog). Steam removed the game's Windows environment (`compatdata/<appid>`) along with it.
2. `tannin steam disable --yes` put back Valve's Steam.app (team `MXGJJ98X76`, signature valid, no
   `DYLD_INSERT_LIBRARIES`) and removed the update freeze. This is the second time that path has worked.
3. Moved to the Trash: `~/Library/Application Support/Tannin`, `~/Library/Application Support/notproton`,
   `Steam/compatibilitytools.d/notproton-tannin`, `Steam/steamapps/compatdata/notproton-template`.
4. Two leftovers of the Steam add-on that were not on the list beforehand, also trashed:
   `Steam/steamapps/compatdata/.notproton-template.lock`, and `Steam/steamapps/common/Steam.dll`, a symlink the
   add-on makes to Steam's own `legacycompat/Steam.dll`.
5. Tannin's settings: `defaults delete` empties a domain but leaves an empty `.plist` behind in
   `~/Library/Preferences`; those were trashed too. `tccutil reset All <bundle id>` only works for an identifier
   macOS still knows an app for.

Afterwards `tannin setup` shows Rosetta and Steam done and everything else to do, no Windows game is installed, and
`compatdata` and `compatibilitytools.d` are empty.

Also learned: no game was ever assigned to Tannin's runner in Steam's `config.vdf`, yet LEGO Builder's Journey
installed and ran. The add-on makes Windows games installable without a per-game compatibility setting, so
"Install in Steam" does not need to write one.

## 2026-11-18: in-app updates, built but not yet switched on

What exists, and how far each part has been taken. Nothing here has been published and no release was made.

- **Sparkle 2.10.1** is inside the app (`scripts/bundle.sh` embeds the framework as its authors sign it and signs the
  app last). The app builds, starts and passes `codesign --verify --deep --strict`. **Updating is off**: the public
  half of the update key is still empty in `bundle.sh`, so the built app has no feed, "Check for Updates…" is
  disabled and Settings shows only the version. No update has been downloaded or installed by any build yet.
- **Screens**, as picked on the design canvas: a sidebar row while an update is waiting, an Updates group in
  Settings, an "Update to Tannin x…" line in the menu bar item, and the Steam-updated notice reporting a quiet check.
  All were photographed from prepared data by `scripts/snapshots.sh` (42 pictures, light and dark) and compared with
  the boards. They have never been driven by a real check; the menu bar line was not photographed at all.
- One sentence differs from the board on purpose. The board says "Tannin 0.2.1 works with the new Steam"; the app
  says "Tannin 0.2.1 is available", because the feed says a newer Tannin exists, not which Steam builds it supports.
- **Move to Applications.** The copy, the set-aside of an older copy, the clearing of the download mark and the
  undo are in `TanninCore` (`AppMove`) with six tests on scratch folders. The question was photographed. **Not
  tried:** the move from a really downloaded copy that macOS runs from its hidden folder, the lookup of that copy's
  real place (`SecTranslocateCreateOriginalPathForURL`, found by name at run time), opening the new copy as a second
  instance, and trashing the copy that was running. The plan is to try exactly that before any release.
- **A bug found on the way:** the notice row on a game's page squeezed its buttons to slivers a few points wide
  whenever its text was long. Fixed; it had been that way since the rebuild and no screenshot had shown it.
- **Website** in `docs/` (landing page, What's New, the notes the update window shows), with one stylesheet, no
  scripts and no fonts or anything else loaded from other sites. Rendered in Chrome at desktop and phone width, light
  and dark, and compared with the boards. GitHub Pages is not turned on, so none of it is public as a website.
  `whats-new.html` and `notes/` are written by `scripts/make-notes.swift` from `CHANGELOG.md`.
- **`scripts/release.sh`** has only ever been run as `--dry-run`. That run listed the five things a real release
  would refuse on today (uncommitted work, main not pushed, Pages off, no update key, no certificate), then built and
  zipped 0.2.0 ad-hoc signed, and wrote the feed, the notes and the Download button into `build/release-dry-run/`.
  The parts after the typed "yes" (tag, GitHub release, fetching the download back, pushing main, waiting for the
  live feed) have never run. Neither has signing with the certificate or with the update key.
- Observed while photographing: on macOS 27 an alert is drawn across two windows (the panel and a glass window
  behind it), so `screencapture -l` of the alert's own window comes out empty. The picture is taken of that part of
  the screen instead.
- Tests: 54 pass here. The tests workflow on GitHub passed on its first run (Swift 6.3 on `macos-26`).

## 2026-11-18: the update key, the certificate, and the local update test

Done with the user at the Mac. Test builds 0.1.90, 0.1.91 and 0.1.92 were signed with the certificate and read
their feed from `http://localhost:8765/`, served from a scratch folder on this Mac. Nothing was published.

- **Update key:** made with Sparkle's `generate_keys`; the private half is in the login Keychain only. The public
  half is in `scripts/bundle.sh`, so builds now carry a feed address and updating is on.
- **Certificate "Tannin Local Signing":** self-signed, code-signing use, valid to November 2036, made with
  `/usr/bin/openssl` and imported with `security import -T /usr/bin/codesign`; the temporary files were deleted in
  the same step. **`codesign` uses it without it being trusted** (macOS lists it as `CSSMERR_TP_NOT_TRUSTED`, and
  signing works). The app's requirement becomes `identifier "io.github.lantelyes.Tannin" and certificate leaf =
  H"9bf3abaf…5fbf"`, the same for every build.
- **A downloaded copy.** 0.1.90 was put in Downloads carrying the mark Safari puts on downloads. macOS refused it,
  the user chose Open Anyway, and Tannin, running from macOS's hidden folder, asked to move itself. **The move
  worked:** Tannin reopened from `/Applications`, no file in the copy still carried the download mark, and the copy
  in Downloads was gone. So `SecTranslocateCreateOriginalPathForURL` found by name, opening the new copy as a second
  instance, and trashing the running original all work on macOS 27.2. (The Trash could not be read from the
  terminal to see the old copy in it.)
- **The update.** Check for Updates… offered 0.1.91 with its notes, and Install Update replaced the app and
  relaunched it as 0.1.91 with the same signing requirement and no download mark. **macOS showed nothing extra:**
  no password prompt, no Gatekeeper warning, no "was prevented from modifying apps" notice. A second update, to
  0.1.92, went the same way.
- **Refusals.** A download with one byte changed, and the genuine download offered with a signature made by a
  different key, were each refused with "The update is improperly signed and could not be validated", and the
  installed version did not change.
- **Daily check.** With the stored last-check time wound back three days, the update window opened by itself
  about five seconds after launch. In a control launch straight afterwards, without winding back, it did not.
- **Settings with real data:** after a real check the Updates group read "Tannin 0.1.92 is available / You have
  0.1.91" with an Update… button. The sidebar row, the menu bar line and the Steam-updated notice have still only
  been seen with prepared data, because this Mac is not set up and has no Steam Play.
- **Found by the test:** Sparkle's licence text was copied into the app read-only, and the download mark cannot
  be taken off a read-only file. `bundle.sh` now makes everything in the app writable.
- **Not done yet:** whether the permission to change Steam survives an update (needs setup and Add Steam Play
  first); Sparkle declining to update a copy still running from Downloads (the move was accepted, so that path was
  not taken); anything on a second Mac; anything against the real feed address.
- **Left on this Mac after the test:** `/Applications/Tannin.app` is test build 0.1.92, which reads its feed from
  `localhost` only (the test server is stopped, so its checks find nothing). It is replaced when 0.2.0 is
  installed. `scripts/local-feed.sh <version>` builds, signs and serves a further test version when the Steam
  permission test is done.

## 2026-11-18: 0.2.0 released, and the website is on

- GitHub Pages serves `docs/` at https://lantelyes.github.io/tannin/ (http redirects to https). Every page and
  image answered 200 and the live landing page was byte-identical to `docs/index.html`.
- A dry run with the real key and certificate found a fault in `release.sh` itself: it compared the certificate's
  fingerprint in the wrong letter case and so rejected a correctly signed app. Fixed before the real run.
- The user ran `scripts/release.sh 0.2.0` and typed the yes. Result: tag `v0.2.0`, a pre-release with
  `Tannin-0.2.0.zip`, and the feed, notes and Download button on the website.
- Checked afterwards from the outside, without signing in: the download's SHA-256 equals the published one; the
  signature in the live feed verifies against that download with the update key; the app inside is 0.2.0, arm64,
  signed by "Tannin Local Signing" with the same requirement as the test builds, and carries the real feed address
  and no local-test setting.
- **Not shown yet:** an installed 0.2.0 finding and installing an update from the live feed. That is what 0.2.1
  is for. The copy in `/Applications` on this Mac is still the local test build.

## 2026-11-18: 0.2.1 released, and the live update shown to work

- The user ran `scripts/release.sh 0.2.1`. Checked from the outside afterwards: the public download matches its
  published hash, the signature and length in the live feed are right for it, and the app inside is 0.2.1 with the
  same signing requirement. The website's Download button and What's New show 0.2.1.
- The 0.1.0 release was deleted on the user's word (its tag stays; its old download link answers 404).
- **The proof.** The published 0.2.0, as downloaded from GitHub, was put in `/Applications` in place of the local
  test build and opened. With no stored last-check time it looked at https://lantelyes.github.io/tannin/appcast.xml
  by itself within a few seconds and offered 0.2.1 with its notes (a list per version, 0.2.1 then 0.2.0). Install
  Update, then Install and Relaunch, left `/Applications/Tannin.app` at 0.2.1, running, validly signed with the same
  requirement. So an installed Tannin updates itself from the real website.
- If the "Ready to Install" window is closed without installing, Check for Updates… brings it straight back.
- **Not covered by that proof:** the 0.2.0 was copied into Applications from the terminal, so it carried no
  download mark. Open Anyway and the move question were shown to work with a local test build, not with the
  published zip, and the move has never replaced a copy that was already in Applications. Still open as before:
  whether the permission to change Steam survives an update, and anything on a second Mac.

## 2026-11-18: graphics layers, tested outside Steam's own window (plan "Graphics layers per game…", Phase 1)

Setup first, from the published 0.2.1 and its own buttons: Wine engine, the toolkit disk image chosen through the
file panel, Steam bridge, Add Steam Play. All six steps finished; the add-on loaded (`notproton.log`). macOS showed
no permission prompt this time. The update freeze was turned on before Steam first opened; Steam stayed on
1794536281.

**Computer use cannot operate Steam.** Steam's windows belong to "Steam Helper", which the tool hides, refuses
clicks on, and will not accept by name. Keys go to whichever allowed app it brings forward instead. Steam's dialogs
can be opened (`steam://install/<id>`) and its window captured from the terminal (`screencapture -l <id>`), but a
click inside Steam has to be the user's.

The tests below use a small probe (`probe.c`, mingw, 64-bit and 32-bit builds) that creates a device with each
Direct3D version and reports the adapter and which DLLs answered, builtin or native. It was run on the runner
directly, and through the add-on's own launch script run by hand with a scratch `STEAM_COMPAT_DATA_PATH`.

What answers today (runner with D3DMetal 4.0b3 linked):

| | 64-bit | 32-bit |
|---|---|---|
| Direct3D 9 | Wine's own (wined3d), device created | Wine's own, device created |
| Direct3D 10 | **fails** (D3DMetal's `d3d10.dll` answers and returns `E_FAIL`) | **fails** (Wine's own, `E_FAIL`) |
| Direct3D 11 | D3DMetal, feature level 11_0 | Wine's own over Vulkan, feature level 9_3 only |
| Direct3D 12 | D3DMetal | Wine's vkd3d over Vulkan creates a device |

Without the toolkit (the engine as shipped): Direct3D 11 is the 9_3 fallback in both bit widths and Direct3D 10
fails. So a runner without D3DMetal is not usable for Direct3D 10/11 unless DXMT is put into it.

- **DXMT 0.80 works, both bit widths, Direct3D 10 and 11** (feature level 11_0, adapter "Apple M2 Max"). Shown three
  ways: its files in a Windows environment with `WINEDLLOVERRIDES=d3d11,dxgi,d3d10core=n`; overlaid into the
  runner's `lib/wine` as builtins; and as an add-on runner variant (below). The engine ships DXMT's three files
  with the 16-byte "Wine builtin DLL" mark at offset 0x40 removed, so they load as natives; writing the mark back
  makes them load from `lib/wine`. 64-bit Direct3D 10 also needs Wine's own `d3d10.dll` back in place of
  D3DMetal's.
- **Routing by bit width works with no knowledge of the game.** With DXMT's files only in `syswow64` and
  `d3d11,dxgi,d3d10core=n,b`, a 64-bit program got D3DMetal and a 32-bit one got DXMT. The same split falls out of
  putting DXMT's builtins only into the runner's `i386-windows`.
- **D3DMetal and DXMT cannot be mixed in one process.** DXMT's `dxgi` with D3DMetal's `d3d12` crashed the probe.
  So a 64-bit game on DXMT has no Direct3D 12, and a 64-bit Direct3D 10 game cannot be served while D3DMetal holds
  `dxgi`: it needs DXMT chosen for that game.
- **DXVK here has no Direct3D 9.** The engine's DXVK (Gcenx's macOS build of 1.10.3) holds only `d3d10core` and
  `d3d11` (plus `dxgi` for 32-bit). The original DXVK 1.10.3's `d3d9.dll` loads but `CreateDevice` fails on
  MoltenVK 1.4.2 (`D3DERR_NOTAVAILABLE`, "DxvkAdapter: Failed to create device"). So Direct3D 9 has only Wine's own
  layer on this stack, and what was said in the interview ("DXVK is the only layer for Direct3D 9") was wrong.
- DXVK's Direct3D 11 works for a 64-bit program on a runner without D3DMetal (feature level 11_0). Its Direct3D 10
  failed (`0x887a0004`) and the 32-bit probe died without output. On a runner with D3DMetal's `dxgi` it creates a
  device but reports D3DMetal's adapter, a mix not to rely on.
- **The add-on already has the per-game mechanism.** NotProton 1.2.6's launch script reads descriptors from
  `notproton/variants/*.conf` (`[id]`, `label`, `src`, `dst`, `build`, `remove`). The launch option
  `NOTPROTON_RUNNER_VARIANT=<id>` makes it clone the runner, lay the `src` tree over `dst`, register new module
  names in the game's environment and start the game from the clone. A descriptor that replaces Wine's own files
  must name the build (`build = tannin-1`), and one that touches `ntdll` or `lsteamclient` is refused. Tried with a
  test descriptor holding DXMT's builtins: the script built `crossover-tannin-1+tannin-dxmt@813855acbd8f`, the
  probe got DXMT for Direct3D 10 and 11 in both bit widths, and without the option it went back to the base
  runner. The run log names the variant used ("runner: variant asked for tannin-dxmt, using tannin-dxmt").
  This needs no file in the game's environment beforehand, no Tannin at launch, and works for a game never started.
- The script also has plugins (`notproton/plugins/*.conf`, switched by `NOTPROTON_<NAME>=…`: environment
  variables, DLL overrides, files staged into `system32`) and shows both in its own panel on Steam's
  Compatibility page.
- Which variables reach the game from launch options: names starting `D3DM_`, `DXMT_`, `DXVK_`, `MTL_`,
  `ROSETTA_`, `CX_GRAPHICS`, and anything written as `NOTPROTON_ENV_<NAME>=value`. `WINEDLLOVERRIDES` is kept and
  merged. A user's `WINEDLLPATH` is appended after the runner's folders, so it cannot replace a builtin.
  `CX_GRAPHICS_BACKEND` is passed through but this free engine does not read it.
- **Moving between engine builds is already handled by the add-on:** a Windows environment from another build
  "runs as is, in either direction", Wine re-runs its setup, and if the game then crashes in its first minute the
  add-on offers to rebuild the environment keeping saves.

**Wine 11.17.** `dappermint/winecx-gptk` `runtime-v4.7.3` matched its hash (`a4b5d634…d331`, 461,131,598 bytes) and
reports `wine-11.17`; it carries the same DXMT 0.80 and DXVK 1.10.3. NotProton's tools found the hook in its
64-bit ntdll (clean `8b32c9f6…4128`, hook RVA `0x52de3`, detour 832 bytes at `0x83360`, patched `4573d521…ef5a`,
723 bytes differ, the patched file re-resolves as `jmp 0x83360`). The detour built here is byte-identical to the
one Bridgeplay publishes for this engine (`e1bbd185…e736`) and the patched hash equals Bridgeplay's. Static check
only; no game has been started on it here.

**Not done yet:** any real game. The three test games are not installed (each needs one click in Steam), so
nothing above has rendered a frame, and frame cap, overlay and the DXMT and DXVK switches are untried.
- Added the same day: a DXVK variant made the same way (DXVK's two files marked as builtins, Wine's own `dxgi` put
  back) was built by the launch script, but the probe then hung with no output and had to be stopped. DXVK has so
  far only worked as native files in a Windows environment. Direct3D 12 under the DXMT variant was not reached.
- This Mac locks its screen after a short idle time, twice during these tests. A locked screen stops every capture
  and click; only the user can unlock it.
- **DXVK, kept on the user's word, runs as native files only.** Marked as a builtin, DXVK's `d3d11.dll` does not
  load at all (error 1114), which is what the hang above was. What works, through the add-on's launch script: a
  variant that puts Wine's own `dxgi`, `d3d10`, `d3d11`, `d3d12` and `d3d12core` back in place of D3DMetal's
  (`tannin-plain` in the test), plus a plugin descriptor in `notproton/plugins/` with `stage = <folder holding
  DXVK's d3d11.dll and d3d10core.dll>` and `overrides = d3d11,d3d10core=n,b`. With
  `NOTPROTON_RUNNER_VARIANT=tannin-plain NOTPROTON_TANNIN_DXVK=1` the 64-bit probe got Direct3D 11 from DXVK
  (feature level 11_0, Vulkan loaded, `d3d11.dll` native). The plugin stages into `system32` only, so this is
  64-bit only; a 32-bit program under the same options gets whatever the runner's 32-bit side holds.
- Switching away from DXVK is clean: with the options removed, the same environment gave D3DMetal again, and DXMT
  with the DXMT variant, although DXVK's two files were still in `system32`. Without the override they are not
  used.

## 2026-11-18: real games on each layer, the 32-bit Steam bridge, and the build of 0.3.0

The three test games finished installing and were started from Steam (`steam://rungameid/<id>`), with launch
options written by `tannin game set`. Windows were captured with `screencapture -l`; `WINEDEBUG=+loaddll` was
added to each game's launch options so the log lists which libraries answered. This Mac: M2 Max, macOS 27.2,
Steam 1794536281, Wine 11.19, D3DMetal 4.0b3, DXMT 0.80, DXVK 1.10.3.

| Game | Layer | Result |
|---|---|---|
| LEGO Builder's Journey (64-bit) | Automatic, which is D3DMetal | Draws its title screen. |
| | D3DMetal by name, overlay on, cap 30 | Draws. The overlay reads "Game Porting Toolkit 4.0b3", "D3D11" and 30.00 fps. |
| | DXMT | Draws. About 10 fps on the title screen with no cap (see the note on speed below). |
| | DXMT, Upscaling 2× | Draws. The overlay reads "MetalFX … Scaling Input Res 1512x982, Target Res 3024x1964, Spatial". |
| | DXVK | Draws. The log reads "DXVK: v1.10.3-20230507-async" and, with background preparing on, "Using 7 async compiler threads". |
| | Automatic with D3DMetal taken out of the runner | Draws on DXMT. |
| Just Cause 2 (32-bit, Direct3D 10) | Automatic, which is DXMT | Plays its opening logos, after the fix below. Not played further. |
| Silent Hunter III (32-bit, Direct3D 9) | Automatic | Starts through Steam on Wine's own layer, then shows its own box "Can not initialize 3D engine". |

What this showed, and what was changed because of it:

- **A Direct3D 12 game crashed on DXMT at first.** LEGO Builder's Journey tries Direct3D 12 before 11. In the DXMT
  copy of the runner Apple's `d3d12.dll` was still there beside DXMT's `dxgi`, and the game died with a page fault.
  The DXMT descriptor now removes `d3d12.dll` and `d3d12core.dll` from that copy; the game's attempt then fails
  cleanly and it goes on to Direct3D 11. Without the toolkit nothing has to be removed: Wine's own `d3d12`
  beside DXMT failed cleanly by itself and the game fell back the same way.
- **32-bit games that need Steam did not start at all.** Both 32-bit games quit at once with `tier0_s.dll … needed
  by steamclient.dll not found`: without the 32-bit ntdll detour the game loads Valve's 32-bit `steamclient.dll`
  as it is, and that file cannot load here. The detour had been left out on 2026-11-17 because it crashed every
  32-bit program. **The real cause was one instruction.** NotProton's `shim32.S` runs `mov ebx, ebp` and then
  `mov esi, WM_REG`; on this engine the resolver finds `wm` in `ebx`, so the detour was handed the frame pointer
  and crashed at its first read (0xb2 into the detour, in `basename_is`). The earlier guess about a fixed load
  address was wrong: the shim already allows for the load address. Tannin's copy reads `WM_REG` first. With the
  rebuilt detour (`e22e92de…de4c`, patched i386 ntdll `5d515cf4…212e`): a fresh `wineboot` has no access
  violation and no Mono error, the 32-bit probe gets DXMT at feature level 11_0, and both games get past Steam
  (`steamclient.dll` and the 32-bit `lsteamclient.dll` load). `Runner.patchedArchitectures` is both again.
  Not checked for 32-bit games: the Steam overlay, achievements, cloud saves.
- **Silent Hunter III's failure is its own.** The log has `NtUserChangeDisplaySettings … returned -2`: the game
  asks for a screen mode this display does not offer. Not a layer matter and not looked into further.
- **Steam's install scripts run through the bridge.** For both 32-bit games Steam ran `iscriptevaluator.exe` with
  the game's `installscript.vdf` before the first start (Just Cause 2's runs `vcredist_x86.exe /q:a` and
  `DXSETUP.exe /silent`); it exited 0 after about two and a half minutes. Wine also carries its own versions of the
  usual runtime libraries: the game's Windows folder holds `msvcr80` to `msvcr120`, `vcruntime140`, `d3dx9_*`,
  `d3dx10_*`, `d3dx11_*`, `xinput1_3`, `xaudio2_7`, and Just Cause 2 loaded Wine's `msvcr80`, `d3dx10_42` and
  `d3dcompiler_47`. .NET is Wine Mono. Nothing was added by Tannin. Not tried: a game that needs Microsoft's own
  .NET Framework or an installer Wine cannot run.
- **Frame cap.** On D3DMetal it holds exactly (30.00 with a cap of 30). On DXMT the setting arrives (`Found config
  env: d3d11.preferredMaxFrameRate=30`) but neither game gave a clean number: LEGO never reached 30 on DXMT and
  Just Cause 2's logo screen sat at about 20. On DXVK the variable is written and was not measured.
- **No speed comparison between the layers can be read from these runs.** With no cap the title screen showed
  about 10 fps on DXMT, and later the same on D3DMetal (on Wine 11.17), while D3DMetal with a cap of 30 held 30.00.
  The game's window was behind Steam's in every run, which may be what held it back. A fair comparison needs the
  game in front and the same scene on each layer.
- **DXMT's upscaling is not what the board said.** It does not draw the game smaller. The game draws at the size it
  chose and DXMT enlarges that picture with MetalFX (1512×982 to 3024×1964 at 2×). The row's caption now says
  so, and "Best speed" is not offered on DXMT, since nothing there buys speed. The user agreed, and chose the
  same for DXVK: its background preparing stays a switch of its own, so "Best speed" is offered on D3DMetal only.
- **Which layer ran.** DXMT and DXVK each write lines of their own into the game's Wine log (`info:  Using feature
  level …`, `info:  DXVK: v…`), with no extra tracing. D3DMetal writes none; it is named only for a 64-bit game on
  the plain runner whose log has Apple's upscaler line (`com.apple.appleneuralengine`), which the DXMT and DXVK
  runs did not have. Direct3D 9 on Wine's own layer cannot be told from the log unless the user has `+loaddll`
  on. When nothing is certain the app says only what Automatic will use.
- A game window that opens behind Steam's window just after Steam restarts can stay black until it is in front
  (seen with DXVK). The same options drew normally on the next start.
- Computer use still cannot click in Steam. Steam's "Select launch option" box for LEGO needed one click from the
  user (with "Always use this option").

Built on this (commit `88c7298`): the layer files and descriptors (`LayerStore`), DXMT inside the runner, per-layer
launch options, the skippable toolkit step, `installed.json`, the after-update step (`Upkeep`), and the screens.
76 tests pass. Every new screen state is photographed by `scripts/snapshots.sh` and was compared with the
"Decided" boards.

Differences from the boards, all from what the games showed:
- The Upscaling caption (above), and no "Best speed" on DXMT or DXVK.
- The 32-bit notice on a game's page is gone, and the Steam Bridge row says "Lets games talk to Steam".
- The after-update row also mentions the Steam bridge for 32-bit games, because the same step adds it.
- "It ran on D3DMetal last time" appears only when the log supports it; a Direct3D 9 game is rarely recognised.

**Not done yet:** playing any of the games past its first screen; a 32-bit Direct3D 11 game; the overlay,
achievements and cloud saves in a 32-bit game; DXVK's frame cap; anything on a second Mac.

## 2026-11-18: a second Wine engine, and moving a game between them (branch `wine-versions`, for 0.4.0)

- **Wine 11.17's patches.** The 64-bit one is as derived earlier (patched `4573d521…ef5a`). The 32-bit one was
  built with the corrected `shim32.S`: clean `cc8a9035…6fd9`, hook RVA `0x4f880`, `wm` in `ebx` here too, detour
  `085df281…7559`, patched `628d0885…5b70`. Both are applied from recipes in Swift and checked against these pins.
- **Installed beside 11.19 on this Mac** with `tannin engine add 11.17` (the download taken from the copy made
  for the earlier test, so its pinned hash was checked but not the network path): runner
  `crossover-tannin-1117`, tool `notproton-tannin-1117`, both ntdll files matching their pins, D3DMetal linked,
  layer files and descriptors written under their own names (`tannin-dxmt-1117`, `NOTPROTON_TANNIN_DXVK_1117`).
- **The add-on takes a second tool.** After Steam restarted, LEGO Builder's Journey pinned to
  `notproton-tannin-1117` (written into Steam's `CompatToolMapping`) started on the 11.17 runner
  (`runner: build tannin-1117 (Tannin (Wine 11.17))` in its run log) and drew its title screen on D3DMetal 4.0b3.
  It used the Windows environment it had on 11.19.
- **Back again.** Unpinned, it started on 11.19 once more. `tannin game restore` then replaced its environment
  with the copy (a marker file written after the copy was gone, the old environment went to the Trash) and
  pinned it back to the version the copy belongs to.
- **Removing.** `tannin engine remove 11.17` moved the engine, its runner, its patched files and its download
  to the Trash and took its line out of the add-on's list. This Mac is back to one engine, as 0.3.0 leaves it.
- The newest engine cannot be removed and the default cannot be removed; an engine with games pinned to it moves
  them to the default first, each with its copy.
- 86 tests pass. The screens (engine list with download, two engines, the Wine Version row pinned, moved and
  pinned to a removed engine) are photographed by `scripts/snapshots.sh`.

**Not done yet:** the engine download from the network through the app's Install button; the app's own Move,
Make Default, Remove and Restore buttons on a real game (the same code was run from the command line); a 32-bit
game on 11.17; DXMT or DXVK on 11.17.

## 2026-11-18: 0.3.0 released, and offered by the live feed

The user ran `scripts/release.sh 0.3.0` (a dry run had passed first; the held website commit was pushed just
before). Checked from outside afterwards:

- Release `v0.3.0` is on GitHub as a pre-release with `Tannin-0.3.0.zip` (2,348,039 bytes) and its `.sha256`.
  The file fetched back without signing in hashes to `71189e88…a6d5`, the same as the published `.sha256`.
- The unzipped app reports 0.3.0, its signature verifies, and its requirement names the same certificate as the
  0.2.1 in Applications (leaf `9bf3abaf…5fbf`). The update signature in the feed verifies against the download.
- The live feed shows 0.3.0 with the notes link, the notes page answers, and the website's button reads
  "Download Tannin 0.3.0". The tests run on GitHub for the release commit passed.
- **The installed 0.2.1 on this Mac was offered the update.** Tannin › Check for Updates… showed "A new version of
  Tannin is available! Tannin 0.3.0 is now available, you have 0.2.1" with the five notes, and the sidebar gained
  its "Update Available / Tannin 0.3.0" row. Installing it was left to the user.
- Seen on the way: this Mac's runner had already been brought up to 0.3.0, and the old 0.2.1 app reads that as
  "Setup isn't finished", because 0.2.1 expects the 32-bit ntdll unpatched. It only happens to an old app looking
  at a newer runner, which needs 0.3.0 to have run first; updating the app clears it.

## 2026-11-18: the Wine version buttons, pressed in the app on real games (0.4.0, merged into `main`)

A 0.4.0 build was opened beside the installed 0.3.0 and driven with computer use. Every step below was a button
in the app; Steam was quit and reopened by the app each time it had to be.

- **Install.** Engine › Wine 11.17 › Install downloaded the 461 MB engine from the network with a progress bar;
  Pause stopped it at 222.6 MB and Resume carried on from there. The row then read "0 games · 1.36 GB".
- **Move.** On LEGO Builder's Journey's page the Wine Version row appeared (it is hidden with one engine).
  Choosing Wine 11.17 asked "Move LEGO® Builder's Journey to Wine 11.17?"; after "Quit Steam and Move" the page
  showed the notice with Restore… and "Wine 11.17 · Set for this game only". Started from Steam, the game's run
  log read `runner: build tannin-1117 (Tannin (Wine 11.17))` and it drew its title screen.
- **Restore.** More › Restore Windows Environment… asked "Put back the copy from November 18 at 4:13 PM?". After
  it, a marker file written into the environment was gone and the row read "Default (11.19)".
- **Make Default.** Wine 11.17 › Make Default moved all three games ("The default. 3 games"), and the same on
  Wine 11.19 moved them back. Remove… is greyed out on Wine 11.19, the engine Tannin sets up.
- **Remove.** With Silent Hunter III pinned to 11.17, Remove… said "Silent Hunter III uses it and will move to
  Wine 11.19. Tannin keeps a copy of its Windows environment first, and Steam quits and reopens. The engine goes
  to the Trash." Afterwards the game was on the default, the engine was gone from the add-on's list and the
  runner still passed every check.
- Two things corrected because of this run: the line at the foot of the sidebar named the newest engine instead of
  the default one, and the Restore question did not say that Steam quits.

This Mac is back to one engine (Wine 11.19) and the copies made by these tests were removed.

**Not done yet:** a 32-bit game or DXMT/DXVK started on 11.17; any of this on a second Mac.

## 2026-11-18: why Silent Hunter III stopped, and the Fixed Window setting (branch `fixed-window`, for 0.5.0)

- **The cause.** The game asks for a 1024 × 768 screen. A small test program on the same Wine listed 132 modes on
  this MacBook, every one in the display's own wide shapes (1024 × 640, 1024 × 665, 1280 × 800 and so on); 1024 × 768
  is not among them and asking for it returns -2, the same refusal as in the game's log
  (`NtUserChangeDisplaySettings … display settings returned -2`). The game then shows "Can not initialize 3D
  engine".
- **The remedy.** Inside a Wine virtual desktop of 1024 × 768 the same program was offered that size and the
  request was accepted. With the virtual desktop set in the game's Windows environment (`HKCU\Software\Wine\
  Explorer`, `Desktop`, and `…\Explorer\Desktops`) and the game started from Steam, it showed its loading screen
  and then its main menu, drawn by Wine's own Direct3D 9 layer. Not played further.
- **Where it has to live.** The add-on's plugins can set variables, DLL overrides and files, not registry values,
  and Wine reads this from the registry only. So it is the one setting kept in a game's Windows environment
  instead of its Steam launch options, and a game needs to have been started once before it can be set.
- **Built** as the user picked from the canvas page "Fixed Window" ("All recommended"): a pop-up row under
  Advanced named Fixed Window; dimmed with the reason for a game never started or running; saved with Save
  Changes, without quitting Steam when nothing else changed; and a notice with "Use 1024 × 768" when the game's
  log shows the refusal. `tannin game window <app id> [1024x768|off]` does the same from the command line.
  Tannin writes it by running Wine's own `reg` in the game's environment, from the engine the game is on.
- The new code reads the setting made by hand on Silent Hunter III as "1024 × 768". 91 tests pass.

**Not done yet:** see the next section.

## 2026-11-18: 0.4.0 released; Fixed Window merged and tried on the real game

- **0.4.0** was published with `scripts/release.sh 0.4.0 --confirm 0.4.0`, the first release made without the
  typed "yes" (the user's go-ahead was given in the conversation beforehand). Checked from outside: the
  download's hash matches the published one, the app in it is 0.4.0 with a valid signature from the same
  certificate, the live feed's update signature verifies against the download, and the website's button names
  0.4.0.
- **Fixed Window through Tannin's own code, on Silent Hunter III.** `tannin game window 15210` read the setting
  made by hand as 1024 × 768. `off`, `800x600` and `1024x768` each changed the two registry values in the
  game's environment and read back correctly; each change took about 11 seconds, nearly all of it Wine starting
  and writing its registry. Started from Steam afterwards, the game opened its window and its log had no
  refused screen size. While it ran, a change was refused with "The game is running. Quit it first, then try
  again." and the setting stayed as it was.
- **The screens.** The Mac's screen was locked, and the system's window capture gives nothing then. The
  snapshot aid gained `TANNIN_SNAPSHOT_DRAW=1`, with which the app draws its windows into the pictures itself
  (glass and materials come out flat), and `TANNIN_SNAPSHOT_ONLY=<start of a scenario name>`. The five Fixed
  Window states were drawn that way in light and dark and read against boards W01 to W05: the row sits under
  Performance Overlay with its caption, the two dimmed states carry their reasons, and the notice has its
  "Use 1024 × 768" button.

**Not done yet:** the row and the notice pressed in the running app on the real game, and the screens seen with
their real glass (both need the screen unlocked); how the game's window was drawn in this last run (it could not
be captured); any other game that needs a fixed window.

## 2026-11-18: Engines & Renderers (0.6.0)

The Engine page was one page for four unlike things, and Apple's toolkit was treated as a subject of its own.
It is now a renderer among three. What was built, and what was seen working:

- **Two pages.** Steam Play (the switch, the freeze, the Steam bridge, unfinished setup, what follows an
  update) and Engines & Renderers (two lists whose rows work the same way). Setup has five steps; an old
  `toolkit-skipped` file is ignored. Nothing on disk moves, and the launch options are unchanged, so a game
  keeps its choice.
- **D3DMetal can be removed, and replacing leaves one version.** `tannin d3dmetal remove` took it out of the
  runner and moved Tannin's copy to the Trash; LEGO Builder's Journey, started from Steam afterwards, ran on
  DXMT (its log has DXMT's feature-level lines). `tannin d3dmetal add <disk image>`, with Steam left open,
  put it back; the next start ran on D3DMetal. Both refuse while a Windows game is running, and that check
  also counts a Wine server left over from a probe a few seconds earlier.
- **What a Direct3D 12 program leaves behind without D3DMetal.** `Tools/smoke/d3d12smoke.exe` on the runner
  with D3DMetal removed: `D3D12CreateDevice` returns `0x80004002`, and DXMT writes
  `warn:  DXGIAdapter: Unknown interface query f0db4c7f-fe5a-42a2-bd62-f2a6cf6fc83e`, which is Wine's own
  Direct3D 12 asking DXMT's DXGI for an interface only Wine's has. LEGO Builder's Journey leaves the same line
  and then DXMT's start-up lines, because it settles for Direct3D 11. So the line alone means "asked"; the
  line with no renderer's start-up lines after it is taken to mean "needed", and the game's page then says so
  with an Add button. That second case has only been seen with the probe, not with a real game.
- **A pop-up entry's second line.** In a `Picker` shown as a pop-up, two texts in a stack draw the first alone.
  The entries of the layer pop-up in 0.3.0 to 0.5.0 were written that way, so their second lines ("Direct3D 10
  and 11") were never on screen; nobody had seen the menu open, because the screen was locked for those
  rounds. A `Button` whose label holds two texts draws both and still selects through its tag. `.badge` on an
  entry draws at its trailing edge, which is where "Add…" sits.
- **In the running app, on this Mac:** D3DMetal removed from its row (the question names the game that uses
  it); the Renderer pop-up then offers D3DMetal with "Add…"; the sheet refused a folder with no toolkit in it
  and said why in place, then took Apple's disk image, showed "Checking Apple's signature…", closed, and left
  the game set to D3DMetal with Save Changes waiting. Wine 11.17 chosen from the Wine Version pop-up asked
  once, downloaded with Steam open while the row showed the download, and the "is here" notice appeared; its
  Move button raised the usual confirmation, and Not Now took the notice away. The engine was removed again
  from its row.
- 98 tests pass. Every state has a picture taken with the system's capture, compared with boards E01 to E08.

**Not done yet:** the move itself after a fetch was not pressed (it would have quit Steam; it is the same call
the pop-up has made since 0.4.0); a disk image dropped on the sheet; a copy Apple did not sign (there is none to
try with); removing D3DMetal with Steam open and then starting a game without restarting Steam (Steam happened
to be closed when it was removed; adding was done with it open); a real game that needs Direct3D 12; a second
Mac.

## 2026-11-18: the setup window, one screen that changes (branch `setup-window`, for 0.6.0)

The five-row checklist is replaced by one window: the person's most played Windows games across the top, one
button, a bar for the whole job, one stop for Steam Play, and Show My Games at the end. The designs are on the
canvas pages "Setup" (the options) and "Decided · Setup" (boards T01 to T05). What was built and seen:

- **One value decides what the window shows.** `SetupPhase` (core) is worked out from the five step states,
  the step that is running, a failure and the Steam Play step. Steam Play being on in Steam.app does not count
  as finished while Tannin's own files are missing; that came up in the run below, where Steam.app has Steam
  Play on and the home folder was empty.
- **The download is 654 MB, not 550.** The old sentence added the engine and the NotProton kit and left out
  Valve's two archives (37.7 and 63.7 MB). Their pins now state their sizes, taken from the files whose hashes
  are pinned, so the bar and "about 650 MB" cover everything.
- **Play time is in `localconfig.vdf`,** under each app beside `LaunchOptions`, as `Playtime` in minutes (LEGO
  Builder's Journey: 53). It is read in the same pass as the launch options.
- **Run from nothing, in the built app, with a home folder in the scratchpad** (`TANNIN_HOME`, and
  `TANNIN_STEAM_APP` pointing at a stand-in Steam.app with no Steam Play in it; both are read by the app only).
  The library was a read-only copy of this Mac's own: 103 games, the seven most played as covers. Set Up
  downloaded all four files (sizes exact), unpacked the engine and built the runner in about a minute, and the
  covers came into colour with it. Pause stopped at 45 of 479 MB and Resume carried on from there. With the
  downloads sent to a dead proxy the window said "The download stopped. Check your connection." with Try
  Again, and no alert. At the last step the button opened the unchanged explanation sheet; it was cancelled.
  Not Now opened the main window. With the real Steam.app (Steam Play on) the same home showed the finished
  screen, and Show My Games opened the main window on the most played game, in the opened Not Installed
  section, scrolled into view, with Install in Steam at the top.
- **The App Management link** `x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles`
  opens System Settings on the page named App Management (macOS 27.2).
- 108 tests pass. Every state has a picture taken with the system's capture, compared with boards T01 to T05.

**Not done:** Add Steam Play was not pressed from the new window (it changes Steam.app), so "Adding Steam
Play…", the refusal by macOS with Open Settings, and the jump to the last screen have only been seen from
prepared data. Rosetta being installed by the window (this Mac has it). A library too small for the band, on a
real account. A second Mac.

## 2026-11-19: the setup window's covers are fixed, and what the jank was (0.7.0)

Tried from nothing on this Mac after 0.6.0, the setup window looked janky: "the cover art seems to pop into
color, it was not smooth". The colour effect is gone, the row is the same seven covers for everyone, and the
way it loads was picked from a live page of options (1D tinted tiles, 2B fade together) before it was built.

- **Part of the jank was a bug.** Between two setup steps `AppModel.run` cleared the progress before the disk
  had been read again, so for a moment the window showed what was there before the step: the Set Up button,
  and the covers back to grey. Progress is now kept until the refresh is done. Resume and Try Again also start
  from where the bar was.
- **The seven** (`SetupArt`, core): Metro Exodus, Fallout 4, Red Dead Redemption 2, Horizon Zero Dawn, Death
  Stranding, DOOM Eternal, Ratchet & Clank: Rift Apart. Each is looked for in Steam's library cache, then in
  `~/Library/Caches/io.github.lantelyes.Tannin/SetupArt`, then fetched from
  `shared.steamstatic.com/store_item_assets/steam/apps/<id>/library_600x900.jpg` (second source
  `cdn.cloudflare.steamstatic.com/steam/apps/<id>/…`). All seven answered on 2026-11-19: 34 to 85 KB each,
  about 450 KB together. They are not hash-pinned, by decision: a replaced cover is shown as it is. A fetched
  file is kept only if it is under 2 MB and the system reads it as a picture between 100 and 4096 pixels each
  way; curl is held to https.
- **No artwork in the app.** Tannin holds three colours per cover (21 in all), taken once by reducing each
  cover to two columns of three pixels and averaging the columns. If Valve replaces a cover, its tint is a
  little off until a Tannin update.
- **Nothing is fetched for a window nobody opened.** At launch only copies already on the Mac are read. The
  fetch happens when the setup window appears, and again when Set Up is pressed if the pictures are still
  missing. On a first run the local copies are read before the window is drawn, so they are there on its
  first frame.
- **Seen in the built app, against a home folder in the scratchpad with none of the seven in it** (a copy
  with no update feed, so the Move to Applications question did not cover the window; the window was recorded
  on its own with ScreenCaptureKit and read frame by frame):
  - first open: the tinted tiles for about 0.3 s, then all seven pictures rising over the same frames for
    about 0.33 s, every tile's values going one way only (no dip), nothing else moving;
  - second open: the pictures in the first frame that shows the window, no tint;
  - downloads sent to a dead proxy: the tinted tiles stay, nothing is left in the cache folder, the rest of
    the window works;
  - Reduce Motion (the launch argument `-reduceMotion YES` sets it for one process only; the Mac's own setting
    was not touched): tint, then the pictures in one step;
  - a whole real setup, the window photographed 1,029 times in a minute: the cover row identical in every
    one, the window the same size throughout, and the Set Up button never back after it was pressed. Paused
    at 102 of 175 MB in the Steam bridge; Resume carried on from there (111 MB a second later).
- **The built tiles match the page.** Light: within a few levels of the page's colours. Dark: the same tile
  over the real window, which is a little lighter and warmer (#29251F) than the page's (#1E1E1E).
- 115 tests pass (nine new, for the seven, their colours, where they are looked for, and what a fetch keeps
  and refuses).

**Not done:** the fade was recorded in dark only, which is how this Mac is set; light was compared in still
pictures. A first click on Pause did nothing; by the photographs' times it landed as the engine finished and was being
unpacked, where Pause is dimmed, but that was not looked at more closely. Add Steam Play was not pressed. A second Mac.

## 2026-12-05: NotProton 1.2.9, winecx 4.8.11 and Wine 11.23 (branch `upgrade-0.8`, for 0.8.0)

What moved: NotProton 1.2.6 to 1.2.9; winecx-gptk 4.8.3 to 4.8.11 as "Wine 11.19" under the same names; and
Wine 11.23 (dappermint's 4.9.0) added as what setup installs on a new Mac. Wine 11.17 stays. The plan and
every answer the user gave are in `~/.claude/plans/make-me-s-plan-velvet-ember-of-723400e0-78a3-4c05-9069-e8e7cc93dc17.md`.

- **Why NotProton.** Its 1.2.7 notes say 1.2.6 crashes Steam at startup on Steam beta build 1795048523 and
  would not work there without the crash either. On this day Valve's stable Mac build was still 1794536281
  (what Tannin had been tried on) and the beta was 1796257707. Valve's files that Tannin pins are the same in
  1.2.9's manifest and are still served. The payload has the same layout plus `bridge/npload.so`, which only
  the FEX detours load; Tannin does not stage it.
- **The patches.** See `Tools/ntdll-patch/UPSTREAM.md`. The refreshed tools rebuild the 4.8.3 and 4.7.3
  patches byte for byte. 4.8.11 takes 4.8.3's two detours unchanged. 4.9.0 needed new ones, and its 32-bit
  patch adds a section, so that file grows. A test applies all eight recipes to the real engine files and
  gets the pinned hashes (`TANNIN_NTDLL_SAMPLES=<folder of unpacked engines> swift test`).
- **Wine's own programs on the new runners.** In a scratch home, with each runner's `bin/wine` and a throwaway
  prefix: `wineboot --init` exits 0 with no access violation and no Mono error in its log; `cmd /c ver` and
  `C:\windows\syswow64\cmd.exe /c ver` both print `Microsoft Windows 10.0.19045`; the prefix's `system32` and
  `syswow64` ntdll are the patched files (for 11.23: `03c22b68…c910` and the grown `f708e6e7…2704`; for 11.19 on
  4.8.11: `384510c3…a0bc` and `dec62ff4…43c3`). `wine --version` reports `wine-11.23` and `wine-11.19`.
- **An install that is behind keeps working.** A Mac with `Engines/winecx-4.8.3` and no note of its bridge
  version is read as Wine 11.19 on 4.8.3 with NotProton 1.2.6: its paths, its patch pins and its record all
  follow what is on disk, setup reads as done, and the Steam Play page offers one row, Update Steam Play.
- **Update Steam Play, run for real three ways** (`TANNIN_E2E_SETUP=1 swift test --filter SetupFromScratch`,
  with `TANNIN_E2E_DOWNLOADS` naming a folder of the engine downloads):
  1. From nothing: Wine 11.23 unpacked, NotProton 1.2.9 fetched from GitHub with progress, runner verified
     with and without D3DMetal, then Wine 11.19 and 11.17 installed beside it, all three sound, 11.23 the default.
  2. An install put together from the 4.8.3 and 1.2.6 downloads as Tannin 0.7 left it. With a file put where
     the new patched ntdll has to go, the update fails late and leaves the engine, the bridge, the runner's two
     ntdll hashes, the layer files and the tools list exactly as they were. Run again without the obstacle it
     ends on 4.8.11 and 1.2.9 with the same tool and launch-option names, and nothing of the earlier releases
     is left.
  3. A clone of this Mac's own install (made by Tannin 0.6.0: 4.8.3, 1.2.6, D3DMetal 4.0b3, Steam Play on)
     together with a copy of its Steam.app. After the update on the copy: both runners sound, D3DMetal back in
     the runner, the add-on inside the copy of Steam replaced and that Steam's signature valid, the record
     reading bridge 1.2.9 and add-on 1.2.9. The real install's add-on, Info.plist, record, tools list and
     bridge hashed the same before and after, and the real Steam kept running throughout.
- **The command line tool in a scratch home.** `TANNIN_HOME` and `TANNIN_STEAM_APP` now apply to `tannin` too.
  With them set, `engine install`, `kit install`, `runner build`, `engine add 11.19` and `steam enable --yes`
  brought a bare home to all five setup steps done, against Valve's own Steam.app from the pinned bundle (which
  ended ad-hoc signed and valid). A Steam.app that is not the one in Applications never has Steam quit, its
  permissions reset or itself registered with macOS on its behalf; the real Steam was running during this and
  its signature and Info.plist did not change.
- 128 tests pass (thirteen new, three of them the real-download runs above).

- **The user's try, the same day, with the build from this branch on their real install** (read from the logs
  afterwards; I started nothing):
  - Update Steam Play pressed in the app: the install went from 4.8.3 and 1.2.6 to 4.8.11 and 1.2.9, and the
    record reads bridge 1.2.9, add-on 1.2.9, D3DMetal 4.0b3 in the runner. Steam started again on build
    1794536281 with `steamclient.dylib 18/18 signatures resolved` and 13/13 hooks installed.
  - Wine 11.23 installed from Engines & Renderers, and Shift At Midnight (appid 3722330, Unity 6, 64-bit,
    Direct3D 11 at level 11.1 on D3DMetal) pinned to it. The game's own log shows the Steam bridge answering
    (`Creating new SteamManager game object`, the user's Steam ID). The user: "its working, it just took a
    while... all looks good".
  - **Its first start was stopped by the add-on's launch script**: `=== aborted during launcher bundle (exit 1)
    before launch ===`, straight after `icon built from …`. That start had first built the prefix template for
    the new runner and cloned the game's prefix from it. The second start, a minute and a half later, went
    through (`game's wine.app updated`, `launcher bundle updated`) and the user quit it after 78 s on a black
    screen; the third ran for two minutes. The cause of the stop was not found: the script runs under
    `set -e`, and no line of its per-game runner step was written to the log. The user chose to release with
    it in the README's known limits.
  - Every start logs `=== bridge missing npload.so ===`. That file is the plugin loader for the FEX detours,
    which Tannin does not stage; games start without it.
  - A black screen for a while is the game's intro video: its log has `WindowsVideoMedia error 0x80004002 …
    Querying IUnknown interface on D3D11 device` and falls back to software decoding.
  - **Not tried by anyone:** a game on Wine 11.19 since its build became 4.8.11 (LEGO Builder's Journey last
    ran on 2026-11-18), a 32-bit game on either new engine, DXMT or DXVK on Wine 11.23.

**Not done, by the user's choice:** no game was started by me on any of this; the user tries the games with a
build from this branch on their real install before any release. Nothing was tried on the Steam beta.
**Not known:** whether the add-on's launch script rebuilds a game's per-game runner copy after the engine
build changes under the same names (the rehearsal copies had no game started afterwards); whether macOS keeps
Tannin's App Management permission across a Tannin update on another Mac. If it does not, Update Steam Play
stops with the "macOS blocked Tannin" message before it changes anything.

## December 23, 2026 — NotProton 1.3.2, winecx 4.9.1, Sparkle 2.11.0 and Toolkit 4.0 beta 4

Worked out from the downloads on Linux, then tried on the Mac on December 22 (last item).

- **winecx 4.9.1** (Wine 11.23) adds two winegstreamer patches, for H.264 video in Unreal Engine 5 games. DXMT is
  still 0.80, DXVK 1.10.3 and MoltenVK 1.4.2. The ntdll patch carries over; see `Tools/ntdll-patch/UPSTREAM.md`.
- **NotProton 1.3.2** has the same payload files, signature sets and Valve files as 1.3.0. Its launch script changed
  a lot. Both places the profile driver edits are still there once each, and the driver made from it parses with `sh -n`.
- **Its launch script rebuilds each game's runner copy** ("layout 2" in the stamp), so the first start of a game
  after the update takes longer.
- **Toolkit 4.0 beta 4** adds `external/CrossArchitecture.framework`, `wine/aarch64-windows` and
  `wine/aarch64-unix`, going by other projects' notes (frankea/Whisky #459, scarletnx/xspe #1937). Apple's download
  needs an account, so the image was not opened at this stage. Tannin now holds the framework to Apple's signature, leaves
  the ARM folders out of its x86_64 runners, and removes all three with D3DMetal. With an `aarch64-unix` folder in
  the runner, NotProton 1.3.2 logs that the runner is incomplete.
- **On the Mac:** Update Steam Play took the real install from 0.12.1 to these releases, and Steam signed in
  afterwards. Apple's own beta 4 image was accepted. One of those notes lists its `wine/x86_64-unix` as empty, but it
  has the files D3DMetal needs. Shift At Midnight reached its main menu on beta 4 with Direct3D 11 and with
  Direct3D 12, and on DXMT once D3DMetal was removed. That is from its logs, not from looking at the picture.
- **Not done yet:** Red Dead Redemption 2 with its profile on NotProton 1.3.2, and an in-app update with Sparkle 2.11.0.

## December 6, 2026 — Red Dead Redemption 2 in Steam

Steam verified an independent copy of RDR2 (app 1174180, build 13773296) and ran its official
prerequisites in a new Wine 11.23 environment. Steam launch options were empty and Tannin was
closed. Rockstar authenticated and displayed its first-run cloud-save choice. The test used
Not Right Now. The game loaded the Windows Vulkan loader, Rockstar’s Vulkan layer and the
patched MoltenVK library. All 22 fixes in the draft applied.

Starting Story reached Chapter 1, Colter. Riding forward advanced the tutorial to matching
Dutch’s speed. After quitting to desktop from the pause menu and pressing Play in Steam
again, the same recipe reached controllable riding on a second launch. The game used its
own graphics defaults. This check covers the opening Story mission on this M2 Max.

## December 23, 2026: KosmicKrisp as an optional renderer

Checked from files:

- `win32u.so` in winecx-gptk 4.7.4, 4.8.11, 4.9.0 and 4.9.1 has CrossOver’s `CX_LIBVULKAN` hook. winecx-gptk
  documents that it only applies while `CX_ACTIVE_GRAPHICS_BACKEND` is `wined3d`.
- The descriptor readers of NotProton 1.3.0 and 1.3.2 both accept the plugin Tannin writes, spaces in the path included, and none
  of the three variables is one their launch scripts reserve.
- DXVK 3.1.1 has no `DXVK_FRAME_RATE` any more. The cap goes in `DXVK_CONFIG` as `dxvk.maxFrameRate`.
- KosmicKrisp has no transform feedback, so Direct3D 10 and 11 stream output won’t work on it.
- winecx-gptk’s tests on an A18 Pro ran Hades (Direct3D 11 and Vulkan), Portal and Sonic Adventure DX on this
  driver patch and DXVK version. Its build of the driver is not the one pinned here.

Run on the Mac on December 22: Tannin installed it, and Shift At Midnight (64-bit) reached its main menu with the
KosmicKrisp driver loaded, going by its logs. Tannin refused to remove it while that game was set to it.

**Not done yet:** a look at the picture, and play past the menu; Red Dead Redemption 2 on KosmicKrisp; 32-bit games,
since NotProton 1.3.0 only copies DLLs into `system32`. NotProton 1.3.2 adds `stage32` for `syswow64`.
