# Where these files come from

Copied from NotProton (https://github.com/NotProtonNot/NotProton), directory `ntdll-patch/`,
tag `v1.2.9` (commit `04117c3f4e9fff86aeefe72949266a8b1fbe73cb`), fetched 2026-12-05. Before that they were
tag `v1.2.6` (commit `e380d11a774bcabb70cc99d4f2dc30882f7eadab`), fetched 2026-11-17.

Licence: GPL-3.0, same as NotProton. Copyright remains with the NotProton authors.

Files: `apply.py`, `build-ntdll.sh`, `build.sh`, `build32.sh`, `build64.sh`, `detour.c`, `detour32.c`,
`link.ld`, `link32.ld`, `link64.ld`, `resolve.py`, `shim.S`, `shim32.S`, `shim64.S`.

What they do: `resolve.py` finds the place in a Wine `ntdll.dll` where a small detour can be attached,
`build.sh` / `build32.sh` compile that detour for the exact file, and `apply.py` writes the patched copy.
The detour makes a game's `steamclient64.dll` hand its calls to the Steam bridge (`lsteamclient.dll`).

They need `python3` with `capstone`, and Homebrew `mingw-w64`. Build outputs go next to the sources and are
ignored by git.

## Tannin's change to `shim32.S` (2026-11-18)

Upstream's 32-bit entry code runs `mov ebx, ebp` and then `mov esi, WM_REG`. On winecx 4.8.3 the resolver finds
`wm` in `ebx`, so the second instruction read the frame pointer instead and the detour crashed every 32-bit
process on its first module load. Tannin's copy reads `WM_REG` first. Every other file is unchanged.
v1.2.9 still has the two instructions in upstream's order, and the resolver finds `wm` in `ebx` on winecx
4.8.11 and 4.9.0 as well, so the change was put back after the files were refreshed.

## What changed upstream between v1.2.6 and v1.2.9, and what it means here

Upstream added a plugin loader to the detours (`NP_PLUGINS`, a call through `NtQueryVirtualMemory`). It is
compiled in only for its FEX (ARM) builds; `build.sh` and `build32.sh` with any other variant produce the same
code as before. `resolve.py` now reserves more room for the 32-bit detour (1680 bytes, was 1376), which only
matters where it chooses the place for it.

Checked on 2026-12-05 with the refreshed files and Homebrew mingw-w64 (GCC 16.2.0): the detours for winecx
4.8.3 and 4.7.3 come out byte for byte as the ones in `prebuilt/`, and `apply.py` gives the same four patched
files as before (the hashes in `Sources/TanninCore/NtdllPatch.swift`). So the recipes for the engines Tannin
already had did not change.

## The engines added on 2026-12-05

- **winecx 4.8.11 (Wine 11.19).** The hook, the place for the detour and every address the detour uses are
  where 4.8.3 has them, so both detours are byte for byte 4.8.3's. Only the files they go into differ.
- **winecx 4.9.0 (Wine 11.23).** New addresses, so new detours. Its 32-bit ntdll has no stretch of padding
  long enough for what `resolve.py` reserves, so `apply.py` adds a section for the detour (upstream's
  "section" placement, which it uses for its own CrossOver builds) and the file grows from 1,141,619 to
  1,146,880 bytes. `make-recipe.py` and `NtdllRecipe` were extended for that (`grownSize`).

The verified 4.7.4 rebuild differs from 4.7.3 only in the PE timestamp and checksum in each architecture. Tannin reuses the 4.7.3 recipe data and checks separate input and output hashes for both builds.

## winecx 4.9.1 (Wine 11.23), added on 2026-12-23

Its two ntdlls differ from 4.9.0's only in the PE timestamp and checksum. `apply.py` with 4.9.0's detours finds the
same hook and the same place in both files; run on 4.9.0's own files it still gives the patched hashes Tannin has
for them. So 4.9.1 shares 4.9.0's detours and recipe data, under its own input and output hashes.

NotProton 1.3.2 changed `resolve.py`, `apply.py`, `build-ntdll.sh` and `build64.sh`, for its ARM (FEX) builds. The
copies here stay at v1.2.9.

## Tannin's own addition

`make-recipe.py` is Tannin's (GPL-3.0). It compares a clean ntdll with the copy `apply.py` produced and prints the
differing bytes as Swift source for `Sources/TanninCore/NtdllRecipe.swift`. The app and the CLI apply that recipe
themselves, so the Python tools are only needed when deriving a patch for a new engine.
