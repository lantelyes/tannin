# Maintaining Tannin game profiles

Tannin reads the catalog in `Sources/TanninCore/Resources/Profiles`. Each game has a Steam app ID, an engine build, a revision and a list of fixes. Shared launcher recipes have immutable numbered revisions. Steam’s managed compatibility tool reads its local copy of this catalog on every Play. Profiles start on. Players can turn a profile off in Game Settings and turn it back on later. Their choice is stored separately from personal settings and survives updates. Resetting personal settings leaves the profile switch and its required Wine version alone.

Red Dead Redemption 2 (1174180) is the first bundled game. Its editable recipe and original Highball documents are in `profile-drafts/1174180`. Make changes in a draft, check first Play and relaunch from Steam, then promote the exact revision you tested.

Drafts for more games wait in `profile-drafts` until someone has played them. [Its README](../profile-drafts/README.md) lists the source of each fix and what to check.

## Start with a published recipe

From a local checkout, build the CLI with `swift build --product tannin`. The copy in a packaged app is `Tannin.app/Contents/Helpers/tannin`. Both use the same commands. Run the following in a development directory. Substitute the game’s own Steam ID and recipe URL when adding another title.

```sh
cli=/path/to/Tannin.app/Contents/Helpers/tannin
draft="$PWD/rdr2-draft"
catalog=/path/to/tannin/Sources/TanninCore/Resources/Profiles

"$cli" profiles import https://github.com/gauthierpiarrette/highball-db/blob/813666d7901969d683715f662cc686b03fc8267a/recipes/games/red-dead-redemption-2.json --app 1174180 --into "$draft"
```

Import writes the original documents under `baseline/`, follows Rockstar’s dependency, and creates editable game and launcher files. Inspect each unresolved item against the original. Record the intended Tannin behavior in typed fixes, then remove that item from the unresolved list. Snapshot the source revision and check the license of any binary separately. A source branch supplied to import resolves to a specific commit.

## Express a fix

Use a unique lowercase ID containing letters, numbers or hyphens. The enabled game and its launcher dependencies share one fix-ID namespace. For example, this fix selects a Wine runner variant when the player uses the automatic renderer.

```json
{
  "id": "vulkan-linear",
  "automaticRendererOnly": true,
  "operation": {
    "variant": {
      "name": "tannin-rdr2-vulkan-1123",
      "aliases": ["rdr2-vulkan-linear-1123"]
    }
  }
}
```

The other supported operations are an environment setting, one game argument, a typed Wine registry value, and a library copy from a known engine layer. For plain WineD3D assets, the optional library format `wineNative` makes a prefix-local copy that Wine can select with a native override. The engine source stays intact. By default a library is copied byte for byte. The validator in `GameProfile.swift` enumerates supported values and destinations. An unsupported operation requires one reviewed runner implementation. Games using existing operations require only recipe data. Set `automaticRendererOnly` on the whole group of dependent fixes. Leave launcher-specific sign-in fixes independent when they are compatible with the other renderers. The runner also protects the player’s renderer by skipping prefix-wide system32 graphics DLL replacements under an explicit choice.

For RDR2, the published recipes supply the Vulkan loader preference, synchronization settings and Rockstar installer registry values. The Tannin translation selects the patched MoltenVK component for the game, WineD3D/OpenGL for the launcher and DXVK for the embedded sign-in browser. The Steam installer supplies the Windows Vulkan runtime and Rockstar software. Revision 2 adds an RDR2-only fullscreen fix on the automatic Vulkan path. It leaves VSync and triple buffering under player control.

Revision 3 includes a game-specific MoltenVK build. It locks access to each swapchain image so two threads cannot request separate Metal drawables for the same frame. See [the build and regression test](../Tools/rdr2-moltenvk/README.md) for the source pins, patch and verification steps.

An existing installation with the profile on on the current Steam bridge offers **Update Profile**. Steam Play can also install the profile during a bridge upgrade. Both paths keep the game’s Wine pin and Steam launch options. When automatic graphics fixes apply, the launcher resolves the legacy runner name `rdr2-vulkan-linear-1123` to the current bundled variant for that process. Turning the profile off and choosing an explicit renderer each bypass this substitution. On a test upgrade, verify the digest of `$CX_ROOT/lib/libMoltenVK.dylib` against the bundled component manifest, then relaunch from Steam and repeat the cabin transition.

- `rdr2Video` with `setting` set to `screenHeight` enables Retina mode for fullscreen at the built-in display’s native pixel width. It fits a 16:10 image to the taller panel so the Dock and menu bar disappear. Windowed modes and lower widths keep their sizes. Explicit Retina launch options take precedence.

The fix edits only the fullscreen height in RDR2’s existing `Settings/system.xml` inside the game’s Wine prefix. A new prefix gets the fix on the next launch after RDR2 writes its settings. The runner remembers the previous height, preserves later player edits and restores the previous value if it still owns that field on the next launch with the profile off. To test an upgrade, start with VSync on and check the Metal frame dimensions, the macOS window bounds and visibility of the Dock during gameplay. A Fullscreen label in RDR2 alone was insufficient on a MacBook Pro.

## Test from Steam

Use a separate test environment. Quit Steam before registering a compatibility tool. Activation overrides only the selected game. An existing opt-out still takes precedence, so turn on the profile for the game being tested.

```sh
"$cli" profiles validate 1174180 --catalog "$draft"
"$cli" profiles activate 1174180 --draft "$draft"
"$cli" profiles install 1174180
```

Start Steam with Tannin closed and press Play. Edits to the draft take effect on the next launch. Inspect `~/Library/Application Support/Tannin/Game Profiles/launches/1174180.json` to see which fixes ran. Supply any account credentials directly to the official launcher.

1. Begin with a new prefix, default Steam launch options, and verified game files without manual DLL or command-line changes. Enter Story, take control, and verify input changes the game state. Run `"$cli" profiles verify 1174180 fresh` after observing gameplay.
2. Quit normally. Start it again from Steam and verify controllable gameplay and the saved state. Run `"$cli" profiles verify 1174180 relaunch`.

The CLI checks two distinct launch IDs and a fingerprint covering the game and all pinned launcher recipes. The maintainer verifies the game on screen. A changed fingerprint requires another pair of runs.

## Promote and package locally

```sh
"$cli" profiles promote 1174180 --draft "$draft" --into "$catalog"
"$cli" profiles end 1174180
swift test
TANNIN_NO_UPDATES=1 ./scripts/package.sh
```

Promotion adds the tested files to the local catalog. Change a shared launcher by creating its next numbered revision and updating the intended games one by one. Increase the game revision when changing an already promoted entry. The next locally packaged app carries those recipes. A repair or update registers the bundled tool while Steam is closed. Test the packaged copy with the draft ended, a fresh prefix and a second Steam launch. Signed release publication is a separate operation.

On an existing installation with the profile on, open the game page before running Steam Play upkeep. **Update Profile** appears when the installed game recipe, one of its pinned launcher recipes, or a bundled driver it references has changed. Run it once, check that **Play** returns, and verify the existing save and launch options. Also try Steam Play upkeep first on a copy of the older install. If upkeep already installed the new profile, the game page should offer **Play** immediately. A game with its profile off stays opted out.

## Restore a test setup

End the draft override. Launch once with the profile off to undo owned changes in that environment. Existing matching settings and later player edits stay with the player. To retire the compatibility-tool mapping entirely, quit Steam and run `"$cli" profiles restore 1174180`. Restore your saved original prefix and game files if you made separate copies for the test. The rollback command restores the previous Steam tool choice. It does not replace an entire Windows environment.

## Write the profile changelog

When shipping a profile revision, prepend an entry to the catalog’s `history/<Steam app ID>.json` array. Include the public revision number, the release date in UTC and a short list of changes the player will notice. Keep published revisions in descending order, newest first. Skip unpublished revisions. For example, the first two public RDR2 revisions are 1 and 3.

```json
{
  "revision": 3,
  "date": "2026-12-11",
  "changes": ["Fixes a Vulkan stall in the opening cabin scene."]
}
```

Validate the promoted recipe and its notes together before packaging.

```sh
"$cli" profiles validate 1174180 --catalog "$catalog" --history
```

Game Settings shows the full history. The update review highlights the entries since the installed revision. Keep these notes separate from Tannin’s app release notes. The history file is display-only, so correcting its text cannot trigger setup, change a recipe fingerprint or affect the game at launch.
