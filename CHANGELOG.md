# What's new in Tannin

Every release, newest first. `scripts/release.sh` won't make a release that has no section here, and
the same text becomes the notes shown in the update window.

## 0.12.1 (December 12, 2026)

- Home keeps game titles readable in short windows and shows the full outline around the selected cover. Games with unsaved changes now have one button to review them.
- Library gives long game titles more room. Game Settings and profile updates show sharper, uncropped cover art.
- Setup details and recovery messages fit better in smaller windows. Manage aligns its panels and gives diagnostic messages more room.
- Fixed stretched and clipped artwork on the Tannin website and What’s New page.

## 0.12.0 (December 12, 2026)

- **Design overhaul.** Tannin has a new icon and a redesigned Mac app. Browse your most-played games on Home, search your Library, and find Steam Play, Wine and downloads in Manage.
- Game profiles apply automatically. Change individual settings and see which ones come from the profile. Reset one change or all your changes for that game.
- Review what’s new before updating a game profile. You can revisit its history in Game Settings.
- First-time setup and updates show what needs to download and when Steam will restart.

## 0.11.0 (December 12, 2026)

- Game pages show which profile, Wine version, and renderer a game uses. If a Wine download is paused, you can see the version still in use and resume the download.
- Before changing Wine, review which games will switch versions and which backups Tannin will replace.
- Steam Play shows what needs attention after an update and how much of each file has downloaded.
- In Logs, choose **Review Report** to see exactly what you’ll copy. You can limit the report to one game.
- If Steam Play offers **Register Profiles** after updating, quit your games and choose it to refresh the shared profile files. Steam will restart if it’s open. Your games keep their Wine settings.

## 0.10.0 (December 11, 2026)

- When an installed game profile has an update, choose **Update Profile** on the game page. Tannin remembers each game's Wine selection and profile preference.
- Red Dead Redemption 2’s Optimized profile fixes a Vulkan stall that could slow the game to a crawl in the opening cabin scene. It also fixes cropped fullscreen video and a visible Dock at full resolution on a Retina MacBook.
- Steam Play updates the NotProton bridge to 1.3.0. Wine 11.17 users get the 4.7.4 runtime build.
- Game pages use the launched game's log to identify its renderer and resolution.

## 0.9.1 (December 8, 2026)

- If Red Dead Redemption 2 needs Wine 11.23, open its page in Tannin and click Install Wine.
  Tannin sets it up for that game. Your other games keep their Wine settings.
- The sidebar shows which games need setup. Once a game is ready, you can play it from Tannin or Steam.

## 0.9.0 (December 6, 2026)

- Each game page now shows Profile. Games with a bundled recipe start on Optimized. Choose
  Default to turn the fixes off for that game. Tannin remembers your choice across updates.
- Profiles apply when you press Play in Steam, even with Tannin closed. Your renderer choice
  takes precedence, and graphics quality stays under your control.
- Red Dead Redemption 2 is the first bundled profile. On Wine 11.23 with the automatic renderer,
  it sets up the Rockstar launcher and runs the game with Vulkan. Steam walks you through the
  official first-run installation.
- After updating, open Steam Play and choose Add game profiles under Finish Updating when offered.
  New installations register the profiles during setup.

## 0.8.0 (December 5, 2026)

- Tannin now sets up a new Mac with Wine 11.23. If you already use Tannin, your games stay on
  Wine 11.19, and you can install 11.23 from Engines & Renderers.
- Wine 11.19 is now a newer build with seven fixes, among them audio that follows your output device.
- The Steam bridge is now NotProton 1.2.9, with support for newer Steam builds and fixes to how game
  file paths are handled.
- After you update Tannin, the Steam Play page offers Update Steam Play. It updates the Steam bridge
  and Wine 11.19 together, a download of about 550 MB. Steam quits during the update, and macOS asks
  for Steam's permissions again.
- You can now remove any Wine version except the default.
- The Steam Play page now says when Steam is on a newer build than the last one tested with Tannin.

## 0.7.0 (November 19, 2026)

- The setup window now shows the same seven game covers for everyone, in full color. They no longer
  start gray and fill in as setup runs.
- The covers download from Steam (about 450 KB) the first time the setup window opens, and are saved
  on your Mac. Until they load, each one shows as a tinted placeholder.
- Fixed the setup window briefly showing the Set Up button again between the Wine and Steam bridge
  downloads.
- Fixed Resume and Try Again restarting the progress bar from zero.
- The setup window no longer changes size.
- Rewrote the text throughout the app, the website, and these notes.
- Renamed Prepare Effects in the Background to Compile Shaders in the Background.
- Error alerts now say what Tannin couldn't do.

## 0.6.0 (November 18, 2026)

- New Engines & Renderers page. It lists your Wine versions and the three renderers (D3DMetal, DXMT,
  DXVK) and shows how many games use each. This is also where you add, replace, or remove D3DMetal.
- "Graphics layer" is now called "renderer".
- Each game's page now starts with its Wine version and renderer. You can install another Wine
  version or add D3DMetal from there.
- Adding D3DMetal is simpler. A sheet links to Apple's download and accepts the disk image by drag
  and drop.
- You can now remove D3DMetal. Games then run on DXMT.
- Steam Play has its own page, with the update freeze and the Steam bridge.
- New setup window. One button downloads everything, then asks before adding Steam Play. The Game
  Porting Toolkit step is gone.
- Setup now reports the real download size, about 650 MB.
- A game's page now tells you when the game needs Direct3D 12 and D3DMetal isn't installed.
- Your games keep their existing settings.

## 0.5.0 (November 18, 2026)

- New Fixed Window setting on a game's page, under Advanced. Some older games, such as Silent Hunter
  III, need a 4:3 resolution that a Mac display doesn't have, and quit with an error. Choose a size
  and the game runs in a window of that size.
- When a game quits for that reason, its page offers Use 1024 × 768.
- Changing Fixed Window doesn't require quitting Steam. The game has to have been played once first.

## 0.4.0 (November 18, 2026)

- You can install Wine 11.17 alongside 11.19 from the Engine page. Your games don't change until you
  switch them.
- Each game can use its own Wine version. Once a second version is installed, a game's page has a
  Wine Version row where you can keep the default or pick another.
- Before a game switches Wine versions, Tannin backs up its Windows environment (its settings, and
  for some games their saves). To go back, choose More > Restore Windows Environment.
- On the Engine page you can make another installed version the default, show it in Finder, or
  remove it. Removing a version first switches the games that use it.

## 0.3.0 (November 18, 2026)

- Each game can choose its graphics layer: Apple's D3DMetal, DXMT, or DXVK. Games start on
  Automatic, which uses D3DMetal for 64-bit games and DXMT for 32-bit games.
- Fixed 32-bit games that need Steam quitting at launch.
- Apple's Game Porting Toolkit is now optional. Without it, games run on DXMT. Direct3D 12 games
  still need it. You can skip it in setup and add it later on the Engine page.
- After updating, open Engine and click Add under "After the Update". It takes a few seconds and
  doesn't download anything or change Steam.
- A game's page shows which layer Automatic uses and, when the game's log says, which layer it last
  ran on.

## 0.2.1 (November 18, 2026)

- No changes. This release tests that Tannin can update itself from its website.

## 0.2.0 (November 18, 2026)

- Tannin can update itself. Choose Tannin > Check for Updates, or let it check once a day. It asks
  before installing.
- If Tannin isn't in your Applications folder, it offers to move itself there, because it can only
  update from Applications.
- When a Steam update turns Steam Play off, Tannin checks for a Tannin update right away and tells
  you if there is one.
- Settings has a new Updates section, and Tannin has a website with these notes.

## 0.1.0 (November 18, 2026)

- The first test build.
