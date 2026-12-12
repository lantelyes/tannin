<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Tannin's icon, a blue six-sided tile with a play triangle">
</p>

<h1 align="center">Tannin</h1>

<p align="center">
  Install and play Windows games from Steam for Mac.<br>
  Free and open source.
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/game-dark.png">
    <img src="docs/screenshots/game-light.png" width="820" alt="Red Dead Redemption 2 in Tannin with the Optimized profile selected">
  </picture>
</p>

> [!WARNING]
> Early test build, tested on one Mac. Expect bugs, and please report them.
> [`FINDINGS.md`](FINDINGS.md) lists what has and hasn't been tested.

## What it does

- Windows games in your Steam library get an Install button, and you install and play them in Steam
  like Mac games. There's no second copy of Steam to sign in to.
- The Tannin app handles setup and gives each game a page where you choose its Wine version,
  renderer, and graphics settings.
- Games with a compatibility profile start on **Optimized**. If the game needs a Wine version you
  haven't installed, click **Set Up Game** on its page. Other games keep their Wine settings.
  To turn off the fixes for one game, choose **Default** from **Profile** under **Runs On**.
  Games without a profile use **Default**. Profiles work when you click Play in Steam.
  [How to add a profile](docs/game-profiles.md)
- Games can run on Apple's D3DMetal, DXMT, or DXVK. Tannin picks one automatically, and you can
  change it per game.
- To check Steam Play and launch games from the menu bar, open **Tannin > Settings** and turn on
  **Show Tannin in the Menu Bar**.
- Everything Tannin uses is free: a Wine build from CodeWeavers' published source, the open-source
  NotProton bridge, and optionally Apple's D3DMetal from your own Game Porting Toolkit download. It
  doesn't use CrossOver.

## A look around

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/setup-dark.png">
    <img src="docs/screenshots/setup-light.png" width="520" alt="The Set Up Tannin window, with seven game covers across the top and Wine downloading">
  </picture>
  <br>
  <sub>Setup is one window. It asks before the last step, which adds Steam Play to Steam.</sub>
</p>

| Engines & Renderers | Steam Play |
|:---:|:---:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/renderers-dark.png"><img src="docs/screenshots/renderers-light.png" width="400" alt="The Engines & Renderers page, listing the Wine versions and the three renderers: D3DMetal, DXMT, and DXVK"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/steam-play-dark.png"><img src="docs/screenshots/steam-play-light.png" width="400" alt="The Steam Play page, showing whether Steam Play is on, the option to pause Steam updates at launch, and the Steam bridge"></picture> |
| See how many games use each Wine version and renderer. | Manage Steam Play and pause Steam updates at launch. |

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/logs-dark.png">
    <img src="docs/screenshots/logs-light.png" width="400" alt="Steam Play logs in Tannin">
  </picture>
  <br>
  <sub>In Logs, click <b>Review Report</b> to choose a game and check the text before you click <b>Copy Report</b>. Nothing is sent.</sub>
</p>

## What you need

- A Mac with Apple silicon running macOS 26 or later.
- Steam for Mac in your Applications folder, signed in at least once.
- About 2 GB of free disk space, before any games.
- For Direct3D 12 games, you'll need Apple's D3DMetal. It's part of the Game Porting Toolkit, a free
  download with an Apple Account.
  [Download it from Apple](https://developer.apple.com/download/all/?q=game%20porting%20toolkit)
  ("Evaluation environment for Windows games", 4.0 beta 3 or newer). Tannin doesn't include it.

## Install

1. Download `Tannin-<version>.zip` from the [Releases page](https://github.com/lantelyes/tannin/releases),
   unzip it, and drag Tannin to your Applications folder.
2. Open Tannin. macOS blocks it the first time because the app isn't notarized. Go to
   **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**.
3. Click **Set Up**. After the download (about 650 MB), click **Review Changes**, then
   **Enable Steam Play**. Steam quits and reopens. If macOS blocks that step, turn on Tannin in
   **System Settings > Privacy & Security > App Management**, then click **Try Again** in Tannin.
4. For Direct3D 12 games, add Apple's D3DMetal in **Engines & Renderers** or from a game's
   **Renderer** pop-up.

Choose a Windows game in Tannin. If it isn't installed, click **Install in Steam**.
Follow any setup prompts on the game's page, then click **Play** in Tannin or Steam.

## Updating

Tannin checks for updates once a day and asks before installing. To check now, choose
**Tannin > Check for Updates**. You can turn off **Check for Updates Automatically** in
**Tannin > Settings**. Tannin rejects any update with a bad signature.

Tannin can only update itself from the Applications folder. If you open it from somewhere else, such
as Downloads, it offers to move itself. [`CHANGELOG.md`](CHANGELOG.md) lists what changed in each
version.

If the sidebar shows **Update Steam Play**, click it to review the steps on the **Steam Play** page.
For example, **Register Profiles** makes Tannin's profiles available in Steam. If Steam is open,
it restarts during registration. If a game's own fixes have changed, click **Update Profile** on
that game's page when offered.

## How it works

A Windows game expects four things a Mac doesn't have. Tannin sets up a translator for each.

| The game expects | Translated by | Your Mac has |
|---|---|---|
| Windows | Wine | macOS |
| Direct3D graphics | A renderer (D3DMetal, DXMT, or DXVK) | Metal |
| An Intel processor | Rosetta | Apple silicon |
| Steam for Windows | The Steam bridge | Steam for Mac |

Tannin also adds Steam Play to Steam for Mac. That's what gives Windows games an Install button and
starts them through all four when you click Play. It does that by adding one file to Steam and
re-signing the app. To undo it, open **Steam Play**, click **Remove** under **Manage**, then confirm
**Remove Steam Play**. Tannin restores a Valve-signed copy of Steam.

## Wine versions

New installations use Wine 11.23. You can install Wine 11.19 and 11.17 alongside it. Tannin offers
only the versions it has a Steam bridge patch for.

To choose a version for one game, open its page and use **Wine Version** under **Runs On**. If you
pick a version you haven't installed, Tannin offers to download it while Steam stays open. You can
pause and resume the download. Tannin asks before switching the game.

To change the default or remove a version, open **Engines & Renderers** and click the ellipsis next
to that version. Review which games will switch and which backups will be replaced before you confirm.

Before switching a game, Tannin backs up its existing Windows environment. To go back, choose
**More > Restore Windows Environment** on the game's page. Tannin moves the current environment
to the Trash, including any newer saves stored there. Steam Cloud saves are unchanged.

A Tannin update can bring a newer Steam bridge or a newer build of your Wine version. When it does,
the **Steam Play** page offers **Update Steam Play**, which updates them together. Steam quits during
the update, and macOS may ask for Steam's permissions again. Your games keep the Wine version they had.

## Renderers

A renderer translates a game's Direct3D calls to Metal, the Mac's graphics API.

| Renderer | Supports | Source |
|---|---|---|
| D3DMetal | Direct3D 11 and 12, 64-bit games only | Apple's Game Porting Toolkit, from your own download |
| DXMT | Direct3D 10 and 11, 32-bit and 64-bit games | Included with Wine |
| DXVK | Direct3D 11 through Vulkan, 64-bit games only | Included with Wine |

For Direct3D games, **Automatic** picks D3DMetal for 64-bit games if you've added it and DXMT
otherwise. Direct3D 9 games use WineD3D, Wine's built-in renderer. Some profiles request Vulkan
on **Automatic**, including Red Dead Redemption 2. An explicit renderer choice takes precedence.

After choosing a renderer, click **Save Changes** or **Save and Play**. Tannin stores your choice in
the game's Steam launch options, so it applies even when Tannin is closed. Tannin leaves any launch
options you typed yourself.

You add, replace, and remove D3DMetal in **Engines & Renderers**. Tannin verifies Apple's signature,
copies only D3DMetal, and doesn't change the disk image.

## Known limits

- Direct3D 12 games need Apple's D3DMetal.
- Direct3D 9 games run on WineD3D, which is slower.
- Older games that need a 4:3 resolution such as 1024 × 768 can't run full screen on a Mac display.
  Choose a size from **Fixed Window** under **Advanced** on the game's page.
- The Steam overlay, achievements, and cloud saves haven't been tested with 32-bit games.
- The first time you start a game on a Wine version you just installed, it may not open. Click
  Play again.
- If Steam updates to an unsupported version, Windows games won't start. Open **Steam Play** to
  check for a Tannin update. Mac games keep working.
- Tannin is signed locally and isn't notarized, so macOS may ask for its permissions again after each
  Tannin update.
- Games with kernel-level anti-cheat don't run.

## What it's made of

| Component | Source | How Tannin gets it |
|---|---|---|
| Steam add-on and Steam bridge | [NotProton](https://github.com/NotProtonNot/NotProton) 1.3.0 | Downloaded, SHA-256 pinned |
| Wine | [winecx-gptk](https://github.com/dappermint/winecx-gptk) 4.9.0 (Wine 11.23, CrossOver 26.3 sources) | Downloaded, SHA-256 pinned |
| Earlier Wine versions (optional) | winecx-gptk [4.8.11](https://github.com/frankea/winecx-gptk) (Wine 11.19) and [4.7.4](https://github.com/dappermint/winecx-gptk) (Wine 11.17) | Downloaded when you install one, SHA-256 pinned |
| D3DMetal (optional) | Apple Game Porting Toolkit 4 | You download it from Apple. Tannin verifies Apple's signature and copies D3DMetal |
| DXMT 0.80, DXVK 1.10.3 | [DXMT](https://github.com/3Shain/dxmt), [DXVK](https://github.com/doitsujin/dxvk) | Included in the Wine download |
| Steam client files | Valve | Downloaded from Valve's servers, SHA-256 pinned |
| The seven covers in the setup window | Valve's Steam servers | Downloaded when the setup window first opens (about 450 KB) and saved on your Mac. If Steam already has a cover, Tannin uses that copy |

Tannin verifies each download's hash before using it. The seven covers are the exception. They're only
displayed, and if Valve replaces one, Tannin shows the new image.

## Build it yourself

```sh
swift build
swift test
scripts/bundle.sh        # build/Tannin.app
scripts/package.sh       # dist/Tannin-<version>.zip
scripts/preview-site.sh  # the website as the next release would publish it, served on this Mac
scripts/release.sh <version> --dry-run   # everything a release does, short of publishing
.build/debug/tannin doctor
```

Build with `TANNIN_NO_UPDATES=1 scripts/bundle.sh` for a copy that doesn't check for updates. Releases are made with
`scripts/release.sh` on the maintainer's Mac, which holds the signing key. Tests run on GitHub for
every push to `main` and every pull request. The script only publishes after you type "yes" or repeat the version with
`--confirm <version>`.

You need Xcode's Swift toolchain (Swift 6.2 or later). The `tannin` command line tool does everything
the app does.

## License

GPL-3.0. See [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE), which credits the projects Tannin builds on,
including [Sparkle](https://sparkle-project.org), which handles updates.

Tannin is not affiliated with or endorsed by Valve, Apple, or CodeWeavers. Steam is a trademark of
Valve Corporation. Game artwork in the screenshots and the setup window belongs to its publishers and
isn't part of Tannin or this repository.
