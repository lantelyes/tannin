<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/art/banner-dusk-dark.svg">
  <img src="docs/art/banner-dusk-light.svg" width="100%" alt="Tannin — Windows games in Steam for Mac">
</picture>

<p align="center">
  <strong><a href="https://github.com/lantelyes/tannin/releases">Download Tannin ↓</a></strong> &nbsp; · &nbsp;
  <a href="#install">Install</a> &nbsp; · &nbsp;
  <a href="FINDINGS.md">Test notes</a> &nbsp; · &nbsp;
  <a href="https://lantelyes.github.io/tannin/whats-new.html">What’s new</a>
  <br>
  <sub>Apple silicon &nbsp; · &nbsp; macOS 26 or later &nbsp; · &nbsp; Free and open source</sub>
</p>

<a name="what-it-does"></a>
**Tannin brings Steam Play to Steam for Mac.** Install and launch compatible Windows games from your usual Steam library. Game profiles apply compatibility fixes automatically. You can customize individual settings for each game.

> [!NOTE]
> This is an early build, tested on one Mac. Check [known limits](#known-limits) before downloading a large game.

<a name="a-look-around"></a>
<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/game-dark.png">
    <img src="docs/screenshots/game-light.png" width="780" alt="Home in Tannin with Red Dead Redemption 2 selected">
  </picture>
</p>

<a name="what-you-need"></a>
## Install

Use an Apple silicon Mac running macOS 26 or later. Put Steam for Mac in Applications and sign in once. Allow about 2 GB of free space before installing games.

1. **Open Tannin.** Unzip the [download](https://github.com/lantelyes/tannin/releases), drag Tannin to Applications and open it. This build is signed locally and isn’t notarized. If macOS blocks it and you trust the download, choose **System Settings → Privacy & Security → Open Anyway**.
2. **Enable Steam Play.** Click **Set Up Tannin** to download about 660 MB. Review the changes and choose **Enable & Restart Steam**. Tannin adds a file to Steam and re-signs the app. Steam quits and reopens.
3. **Pick a game.** Choose **Install in Steam** if needed. If you see **Set Up Game**, click it to set up the Wine version that game needs. Your other games keep their Wine versions. Press **Play** in Tannin or Steam.

<details>
<summary><strong>If macOS blocks the change to Steam</strong></summary>

Open **System Settings → Privacy & Security → App Management**, allow Tannin to update Steam and click **Try Again** in Tannin. macOS may ask for permissions again after an update.

</details>

<details>
<summary><strong>If your game uses Direct3D 12</strong></summary>

Sign in with your Apple Account and [download the Game Porting Toolkit](https://developer.apple.com/download/all/?q=game%20porting%20toolkit). Choose “Evaluation environment for Windows games” 4.0 beta 3 or newer. In **Manage → Wine & Graphics**, add D3DMetal from the disk image. Tannin checks Apple’s signature and copies D3DMetal. The disk image stays unchanged.

</details>

<details>
<summary><strong>Restore the original Steam app</strong></summary>

Open **Manage → Steam Play**, click **Remove** and confirm **Remove Steam Play**. Tannin restores a Valve-signed copy of Steam.

</details>

## One game at a time

Select a game on **Home** or in **Library**, then open **Game Settings**. Changes also apply when you launch from Steam with Tannin closed.

| To change | In Game Settings |
| --- | --- |
| Compatibility fixes | **Game profile** starts on when a profile is available. Turn it off to troubleshoot. Tannin remembers your choice across updates. |
| Wine | Follow the library setting or pick a **Wine version** for this game. If the profile requires a specific version, turn off **Game profile** to choose another. |
| Graphics | Pick a **Renderer** to override the profile’s choice. Other compatible fixes stay on. Reset one change or all your custom settings, then choose **Save** or **Save & Play**. |

<a name="wine-versions"></a>
<details>
<summary><strong>Wine versions and backups</strong></summary>

New setups start on Wine 11.23. You can install 11.19 and 11.17 alongside it. Open **Manage → Wine & Graphics** to pause or resume a download. Choose **Make Default** to review which games will switch and which backups Tannin will replace.

Tannin backs up a game’s Windows environment before switching versions. **Game Settings → Advanced → Restore** moves the current environment to the Trash, including any newer saves in it. Steam Cloud saves stay as they are.

</details>

<a name="how-it-works"></a>
<a name="renderers"></a>
<details>
<summary><strong>Graphics and renderers</strong></summary>

Tannin uses Wine to run Windows programs and Rosetta to translate Intel instructions on Apple silicon. The Steam bridge connects the game to Steam for Mac. A renderer translates Direct3D graphics to Metal.

| Renderer | Use |
| --- | --- |
| D3DMetal | Direct3D 11 and 12 for 64-bit games. Add it from Apple’s toolkit. |
| DXMT | Direct3D 10 and 11 for 32-bit and 64-bit games. Included with Wine. |
| DXVK | Direct3D 11 through Vulkan for 64-bit games. Included with Wine. |
| KosmicKrisp | Direct3D 9 to 11, and games that use Vulkan themselves, for 64-bit games. Experimental. Optional download. |
| WineD3D | Direct3D 9. Built into Wine. |

For Direct3D games, **Automatic** uses D3DMetal for 64-bit titles when available and DXMT for other supported titles. Direct3D 9 uses WineD3D.

[KosmicKrisp](https://docs.mesa3d.org/drivers/kosmickrisp.html) is Mesa’s Vulkan driver for Apple silicon. Tannin pairs it with DXVK 3, which needs Vulkan features that MoltenVK lacks. To try it, install it under **Manage → Wine & Graphics**, then choose it as a game’s renderer. All other games stay on MoltenVK, including Red Dead Redemption 2 with its game profile.

The Red Dead Redemption 2 profile tells the game to use Vulkan on its next launch. If you choose a different renderer, Tannin stops adding the Vulkan launch option. Check the graphics API in the game as well. Tannin preserves your own Steam launch options.

</details>

<details>
<summary><strong>See the setup and management screens</strong></summary>

| First setup | Game settings |
| --- | --- |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/setup-dark.png"><img src="docs/screenshots/setup-light.png" width="400" alt="Tannin’s welcome screen before installing Steam Play"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/settings-dark.png"><img src="docs/screenshots/settings-light.png" width="400" alt="Game Settings for Red Dead Redemption 2"></picture> |

| Wine & Graphics | Steam Play |
| --- | --- |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/renderers-dark.png"><img src="docs/screenshots/renderers-light.png" width="400" alt="Manage Wine versions and graphics renderers"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/steam-play-dark.png"><img src="docs/screenshots/steam-play-light.png" width="400" alt="Steam Play status and available updates"></picture> |

</details>

To launch games and check Steam Play from the menu bar, turn on **Show Tannin in the Menu Bar** in **Tannin → Settings**.

## Updating

Choose **Tannin → Check for Updates** in the copy in Applications. Tannin checks daily by default, asks before installing and rejects updates with invalid signatures. You can turn off **Check for Updates Automatically** in **Tannin → Settings**. [See what changed](https://lantelyes.github.io/tannin/whats-new.html).

- **Update Steam Play** installs a newer Steam bridge or updates an existing Wine build. Quit your games first. Steam closes during the update. Each game keeps its Wine version.
- **Register Profiles** makes the bundled profiles available in Steam. If you see it under **Manage → Steam Play**, review the changes first. Steam restarts if it’s open.
- **Update Profile** on a game’s page lets you review new fixes before applying them. You keep your custom settings.

<details>
<summary><strong>See a game profile update</strong></summary>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/profile-update-dark.png"><img src="docs/screenshots/profile-update-light.png" width="760" alt="Review changes to a game profile and see which settings stay in place"></picture>

</details>

## Known limits

- Games that require kernel-level anti-cheat won’t run.
- Direct3D 12 needs Apple’s D3DMetal. Direct3D 9 uses WineD3D, which can be slower.
- Older games that require 4∶3 resolutions such as 1024 × 768 may need a window. Choose a size under **Game Settings → Advanced → Fixed Window**.
- Steam overlay, achievements and cloud saves haven’t been tested with 32-bit games.
- If a game doesn’t open the first time after a Wine change, press **Play** again.
- If Steam updates to an unsupported version, Windows games won’t start. Open **Steam Play** to check for a Tannin update. Mac games keep working.

<details>
<summary><strong>Report a problem</strong></summary>

Open **Manage → Diagnostics → Review Report**, choose the game and check the text before clicking **Copy Report**. Remove private information before [opening an issue](https://github.com/lantelyes/tannin/issues). Tannin doesn’t send the report.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/logs-dark.png"><img src="docs/screenshots/logs-light.png" width="760" alt="Tannin diagnostics for Steam Play"></picture>

</details>

## Build and contribute

[Write a game profile](docs/game-profiles.md) · [Browse the source](Sources/) · [Review the changelog](CHANGELOG.md)

<a name="build-it-yourself"></a>
<details>
<summary><strong>Build it yourself</strong></summary>

Use Xcode’s Swift 6.2 or newer toolchain.

```sh
swift build
swift test
scripts/bundle.sh        # build/Tannin.app
scripts/package.sh       # dist/Tannin-<version>.zip
scripts/preview-site.sh  # Preview the upcoming website on this Mac
.build/debug/tannin doctor
```

Use `TANNIN_NO_UPDATES=1 scripts/bundle.sh` for a build with updates disabled.

GitHub runs tests on each pull request and push to `main`. The maintainer signs releases on the Mac holding the update key. Run `scripts/release.sh <version> --dry-run` to rehearse a release without publishing. Check the output for anything that would block publication.

</details>

<a name="what-its-made-of"></a>
<details>
<summary><strong>Components and downloads</strong></summary>

| Component | Source | How Tannin gets it |
|---|---|---|
| Steam add-on and Steam bridge | [NotProton](https://github.com/NotProtonNot/NotProton) 1.3.2 | Downloaded, SHA-256 pinned |
| Wine | [winecx-gptk](https://github.com/dappermint/winecx-gptk) 4.9.1 (Wine 11.23, CrossOver 26.3 sources) | Downloaded, SHA-256 pinned |
| Earlier Wine versions (optional) | winecx-gptk [4.8.11](https://github.com/frankea/winecx-gptk) (Wine 11.19) and [4.7.4](https://github.com/dappermint/winecx-gptk) (Wine 11.17) | Downloaded when you install one, SHA-256 pinned |
| D3DMetal (optional) | Apple Game Porting Toolkit 4 | You download it from Apple. Tannin verifies Apple's signature and copies D3DMetal |
| DXMT 0.80, DXVK 1.10.3 | [DXMT](https://github.com/3Shain/dxmt), [DXVK](https://github.com/doitsujin/dxvk) | Included in the Wine download |
| KosmicKrisp 27.0.0-devel (optional) | [Mesa](https://docs.mesa3d.org/drivers/kosmickrisp.html), built for Intel by [windoof-wine](https://github.com/mkloubert/windoof-wine) | Downloaded when you install it, SHA-256 pinned |
| DXVK 3.1.1 (optional) | [DXVK](https://github.com/doitsujin/dxvk) | Downloaded with KosmicKrisp, SHA-256 pinned |
| Steam client files | Valve | Downloaded from Valve's servers, SHA-256 pinned |
| The seven covers in the setup window | Valve's Steam servers | Downloaded when the setup window first opens (about 450 KB) and saved on your Mac. If Steam already has a cover, Tannin uses that copy |

Tannin verifies each download's hash before using it. The seven covers are the exception. They're only
displayed, and if Valve replaces one, Tannin shows the new image.

</details>

## License

[GPL-3.0](LICENSE) · [Credits and notices](NOTICE)

Tannin is independent of Valve, Apple and CodeWeavers. Steam is a trademark of Valve Corporation. Game artwork in the screenshots and setup window belongs to its publishers.
