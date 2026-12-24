# Tannin's own KosmicKrisp build

Wine runs as an Intel program under Rosetta, so it can only load an Intel (x86_64) Vulkan driver. Mesa and Khronos
publish none for macOS. These scripts build one from their source:

- Mesa's KosmicKrisp driver, with one patch
- Khronos's Vulkan loader, which sits between Wine and the driver

| File | What it does |
|---|---|
| `pins.sh` | The exact commits that are built |
| `patches/` | Turns on `fillModeNonSolid`, which DXVK 3 refuses to start without. By Nilton Perim Neto, from [winecx-gptk](https://github.com/dappermint/winecx-gptk/pull/17) |
| `build.sh` | Builds both and packs `kosmickrisp-x86_64.tar.xz` |
| `verify.sh`, `probe.c` | Load the result as a Mac program and through Wine, and draw with it if there is a GPU for it |

The **KosmicKrisp** workflow runs all of it on GitHub's Mac when a pull request changes these files, or by hand from
the Actions page. The archive is kept with the run. The workflow can't publish it.

## What GitHub's Mac can't check

KosmicKrisp needs a GPU with Metal 4, and GitHub's virtual Mac has none. There, the checks stop once Wine has loaded
the driver and asked it for a GPU. Drawing needs a real Apple Silicon Mac:

```sh
Tools/kosmickrisp/verify.sh kosmickrisp-x86_64.tar.xz <Vulkan-Headers>/include
```

## Moving to a newer Mesa

1. Change `mesa_commit` in `pins.sh`. If the patch no longer applies, the build stops before compiling anything.
2. Run the workflow, then the command above on a real Mac, then a game.
3. Publish the archive and change `Pins.kosmicKrisp` to its address, hash and size.

Homebrew's tools aren't pinned, and Mesa's shader compilers use its LLVM. `build-tools.txt`, next to the archive,
lists the versions used.
