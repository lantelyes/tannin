# Reproduce the RDR2 MoltenVK driver

Run from the repository root on macOS. The reference build uses Xcode 27.2
(27B52, macOS SDK 27.2), Python 3.9.6, CMake 4.5.1 and Ninja 1.13.2.

```sh
out="$(mktemp -d)"
python3 Tools/rdr2-moltenvk/build.py --output "$out/libMoltenVK.dylib"
```

The script downloads pinned inputs over HTTPS, checks SHA-256 before use and
builds in a temporary directory. It writes a new output file only after the
regression passes and the ad hoc signed x86_64 driver matches the SHA-256 in
[component.json](../../Sources/TanninCore/Resources/Profiles/components/tannin-rdr2-vulkan-1123/component.json).
A different toolchain may produce a different digest. The script leaves the
bundled component and installed engines alone.

For an offline build, add `--cache /path/to/Build` with these files directly
inside that directory. Missing inputs stop the build.

- `mvk.tar.gz`, `SPIRV-Cross.tar.gz`, `Vulkan-Headers.tar.gz`, `cereal.tar.gz`
- `moltenvk-shadow-import.patch`, `moltenvk-linear-fallback.patch`, `moltenvk-shadow-readback.patch`

The manifest pins MoltenVK and Highball. MoltenVK's `ExternalRevisions`
supplies dependency commits. The build checks the four archive hashes in
`build.py` and the four patch hashes in the manifest. It applies the three
Highball patches in the order above, then Tannin's `moltenvk-single-drawable.patch`.

## Test the fix without building the driver

```sh
python3 Tools/rdr2-moltenvk/build.py --check-only
```

This also accepts `--cache` and needs only the MoltenVK archive and Highball
patches. The harness compiles the actual drawable getter and release method
before and after Tannin's change. It pauses one caller inside a fake provider
while another requests the same image. Across 32 trials per build, the
baseline must make two requests and leave one orphaned retain. The patched
build must share one drawable and release it cleanly. It also checks
reacquisition, headless rendering, invalid formats and empty responses.
Frame pacing still needs a separate in-game test.
