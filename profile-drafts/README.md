# Profile drafts

Each folder is one game's editable recipe, named by Steam app ID, with the published recipe it came from under `baseline/`. Tannin doesn't ship these. Only Red Dead Redemption 2 (1174180) has been played and promoted.

**None of the five drafts below has been run in a real game with Tannin.** Each fix comes from someone else's result, usually on another Wine build. Follow [Test from Steam](../docs/game-profiles.md#test-from-steam) before promoting one.

Sources are [highball-db](https://github.com/gauthierpiarrette/highball-db/tree/f224eb465bd09e966343715e84edc2fb2f8ebe49) recipes and game pages at commit `f224eb4` (CC0). "Reported" means a player's report there that its maintainer did not check.

| Game | Problem | Fix | Evidence |
| --- | --- | --- | --- |
| Warframe (230410) | The launcher window is black, so the game can't update or start | Turn off `dwrite` for `Launcher.exe` | [Recipe](https://github.com/gauthierpiarrette/highball-db/blob/f224eb465bd09e966343715e84edc2fb2f8ebe49/recipes/games/warframe.json): checked by its maintainer on Wine 10. Reported on Wine 11 with the same recipe, 91 minutes on an M5 |
| Grand Theft Auto V Legacy (271590) | Rockstar sign-in, then BattlEye asks to install a driver Wine can't run | The Rockstar launcher recipe RDR2 uses, plus `-nobattleye` | [Game page](https://github.com/gauthierpiarrette/highball-db/blob/f224eb465bd09e966343715e84edc2fb2f8ebe49/db/games/grand-theft-auto-v.json): its maintainer played story mode with DXMT on Wine 11 |
| Marvel's Guardians of the Galaxy (1088850) | A false warning about an old graphics driver before launch | Turn off `amd_ags_x64` for `gotg.exe` | [Recipe](https://github.com/gauthierpiarrette/highball-db/blob/f224eb465bd09e966343715e84edc2fb2f8ebe49/recipes/games/marvels-guardians-of-the-galaxy.json): checked by its maintainer with D3DMetal on Wine 11 |
| The Last Caretaker (1783560) | The menu's video leaves a black window | Turn off `mfplat` for `VoyageSteam-Win64-Shipping.exe` | [Recipe](https://github.com/gauthierpiarrette/highball-db/blob/f224eb465bd09e966343715e84edc2fb2f8ebe49/recipes/games/the-last-caretaker.json): checked by its maintainer in the demo on Wine 10. Full game reported for 188 minutes on Wine 10 |
| Five Nights at Freddy's (319510) | The fullscreen picture is off-centre and clipped | Set `EmulateModeset` for `FiveNightsatFreddys.exe` | [Recipe](https://github.com/gauthierpiarrette/highball-db/blob/f224eb465bd09e966343715e84edc2fb2f8ebe49/recipes/games/five-nights-at-freddys.json): checked by its maintainer with DXVK on Wine 10. [Wine 11.23](https://github.com/wine-mirror/wine/blob/wine-11.23/dlls/win32u/sysparams.c) still reads the setting per program |

## What to check in each game

Start each game once with its profile off. If the problem doesn't appear, the fix isn't needed and the draft should be dropped.

- **Warframe.** The launcher draws its text and Play button, updates the game and starts it. Then finish a mission. The source recommends DXMT; Automatic picks D3DMetal when it is installed.
- **Grand Theft Auto V Legacy.** Story mode only. GTA Online needs BattlEye and won't work.
  - The source passed `-nobattleye` as a Steam launch option. Tannin's argument fix writes it to `commandline.txt` in the game folder, and it isn't confirmed that the Rockstar launcher reads it there. Player reports turned up in a web search were mixed. If BattlEye still appears, the draft fails. Turning BattlEye off in the Rockstar launcher's settings is the manual way round it.
  - The source ran the game on DXMT. Automatic picks D3DMetal when it is installed, which the source didn't try.
- **Marvel's Guardians of the Galaxy.** Needs D3DMetal. The source turned the file off for every program; this draft does it for the game only. Choose Play Game and reach the opening scene, because Wine builds without a fiber fix crash there. Tannin's Wine 11.23 build [carries one](https://github.com/dappermint/winecx-gptk/blob/runtime-v4.9.0/patches/0001-ntdll-kernelbase-keep-the-fiber-pointer-at-gs-0x20-on-macOS.patch), a different patch from the source's.
- **The Last Caretaker.** Needs D3DMetal. The fix removes the menu's background video. Wine build 4.9.1 [changes how video frames are handed over](https://github.com/dappermint/winecx-gptk/blob/runtime-v4.9.1/patches/0010-winegstreamer-disable-D3D-awareness-on-macOS.patch) and may cure this without a profile, so test on 4.9.1 with the profile off first. The black window appears from the second launch on.
- **Five Nights at Freddy's.** The menu fills the screen and is centred, on a display that isn't 16:10. Play a night: the source saw it drop to about 18 to 27 fps on macOS 27 whatever the settings.

## Looked at, no draft

- **Hogwarts Legacy and Death Stranding.** Their published recipes turn on AVX. Tannin already does that for every game, so there is nothing to add.
- **Cyberpunk 2077.** Also needs AVX, plus `--launcher-skip` on its command line. Profile arguments go into `commandline.txt`, which is a Rockstar convention, so this needs a new kind of fix in the runner. Until then, add it in Steam's launch options.
- **Helldivers 2.** Can't run. It moved to Easy Anti-Cheat in October 2026, which has no version for Wine on a Mac.
- **Grand Theft Auto V Enhanced.** Reports conflict: it plays on some M4 and M5 Macs and fails on an M1 Pro. No fix is known.
- **Dark Souls III.** One player's crash in its settings menu stopped with `EmulateModeset`. Another played three hours on Wine 11 without mentioning it.
- **Fort Solis.** Reported to need the same `mfplat` fix as The Last Caretaker, on Wine 10 only. Revisit after testing that one.
