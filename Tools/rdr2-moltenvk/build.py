#!/usr/bin/env python3
"""Rebuild and verify Tannin's x86_64 RDR2 MoltenVK component on macOS."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
COMPONENT = REPO / "Sources/TanninCore/Resources/Profiles/components/tannin-rdr2-vulkan-1123"
ARCHIVES = {
    "mvk": ("KhronosGroup/MoltenVK", "c6ced1eb31827be7f10e2d8d77087486c75e595ab068e665a712d73b99a8ff06"),
    "SPIRV-Cross": ("KhronosGroup/SPIRV-Cross", "b81b9956289950570953738e666a031ca32ff64e4fc925eba89f227c42109518"),
    "Vulkan-Headers": ("KhronosGroup/Vulkan-Headers", "f492279345cbc10708b64fcd432b3ff6c8246a5837c4db2b649abba00cf82208"),
    "cereal": ("USCiLab/cereal", "12e10fb541270632f6683286ce8c7e8c321fe4addb53fa91ed498b95c1758f93"),
}
HIGHBALL_PATCHES = ("shadow-import", "linear-fallback", "shadow-readback")


def verify(path, expected):
    actual = hashlib.sha256(path.read_bytes()).hexdigest()
    if actual != expected:
        raise SystemExit(f"{path.name} SHA-256 mismatch\nexpected {expected}\n     got {actual}")


def run(directory, *args, **kwargs):
    subprocess.run(args, cwd=directory, check=True, **kwargs)


def fetch(path, url, expected, cache):
    if cache is not None:
        source = cache / path.name
        if not source.is_file():
            raise SystemExit(f"Missing offline input {source}")
        shutil.copyfile(source, path)
    else:
        run(path.parent, "curl", "--fail", "--location", "--silent", "--show-error",
            "--proto", "=https", "--proto-redir", "=https", "--output", path, url)
    verify(path, expected)


def extract(root, name, revision, cache):
    repo, digest = ARCHIVES[name]
    archive = root / f"{name}.tar.gz"
    fetch(archive, f"https://codeload.github.com/{repo}/tar.gz/{revision}", digest, cache)
    (root / name).mkdir()
    run(root, "tar", "-xzf", archive, "-C", name, "--strip-components=1")


def prepare(root, manifest, cache):
    mvk = root / "mvk"
    highball = manifest["buildSource"].rsplit("/", 1)[1]
    for name in HIGHBALL_PATCHES:
        patch = root / f"moltenvk-{name}.patch"
        remote = f"spike/patches/{patch.name}"
        url = f"https://raw.githubusercontent.com/gauthierpiarrette/highball/{highball}/{remote}"
        fetch(patch, url, manifest["sourceFileSHA256"][remote], cache)
        run(mvk, "patch", "-f", "-F0", "-p1", "-i", patch)

    image = mvk / "MoltenVK/MoltenVK/GPUObjects/MVKImage.mm"
    original = image.read_text()
    local_patch = REPO / manifest["localPatch"]
    verify(local_patch, manifest["localPatchSHA256"])
    run(mvk, "patch", "-f", "-F0", "-p1", "-i", local_patch)
    verify(image, "ef3500ea62ccffe0559314f68c829e20f87ca651f600dbe64c65048d7a543e8d")
    regression(root, "original", original)
    regression(root, "patched", image.read_text())


def regression(root, label, source):
    # Compile the exact two methods against a controlled, GPU-free drawable provider.
    def method(signature):
        if source.count(signature) != 1:
            raise SystemExit(f"Expected one definition of {signature}")
        start = source.index(signature)
        return source[start:source.index("\n}", start) + 2]

    getter = method("id<CAMetalDrawable> MVKPresentableSwapchainImage::getCAMetalDrawable() {")
    release = method("void MVKPresentableSwapchainImage::releaseMetalDrawable() {")
    (root / "methods.inc").write_text(getter + "\n\n" + release)
    env = dict(os.environ, TMPDIR=str(root), CLANG_MODULE_CACHE_PATH=str(root / "modules"))
    run(root, "xcrun", "clang++", "-std=c++17", "-O2", "-fno-objc-arc", "-Wall", "-Wextra",
        "-Werror", "-I", root, HERE / "harness.mm", "-framework", "Foundation", "-o", label, env=env)
    run(root, root / label, label, timeout=20, env=env)


def build(root, revision, cache):
    # The hashed MoltenVK archive pins the dependency commits in ExternalRevisions.
    for name in ("SPIRV-Cross", "Vulkan-Headers", "cereal"):
        pin = root / "mvk/ExternalRevisions" / f"{name}_repo_revision"
        extract(root, name, pin.read_text().strip(), cache)

    cmake = root / "mvk/CMakeLists.txt"
    config = cmake.read_text()
    marker = "include(MoltenVK_CPM_Cache)"
    if config.count(marker) != 1:
        raise SystemExit("Expected one MoltenVK dependency setup block")
    cmake.write_text(config.replace(marker, (HERE / "PinnedDependencies.cmake").read_text()))
    run(root, "cmake", "-G", "Ninja", "-S", "mvk", "-B", "driver",
        "-DCMAKE_OSX_ARCHITECTURES=x86_64", "-DCMAKE_BUILD_TYPE=Release",
        "-DCMAKE_OSX_DEPLOYMENT_TARGET=14.0", "-DMVK_EXCLUDE_SPIRV_TOOLS=ON",
        "-DCMAKE_POLICY_VERSION_MINIMUM=3.10", "-DMOLTEN_VK_WITH_CCACHE=OFF")
    # Archive builds lack the revision metadata used by the upstream build.
    derived = root / "driver/MoltenVK/mvkGitRevDerived.h"
    derived.write_text(f'static const char* mvkRevString = "{revision}";\n')
    run(root, "cmake", "--build", "driver", "--target", "MoltenVK", "-j", "6")
    binary = root / "libMoltenVK.dylib"
    shutil.copyfile(root / "driver/MoltenVK/libMoltenVK.1.4.2.dylib", binary)
    run(root, "codesign", "--force", "-s", "-", binary)
    run(root, "codesign", "--verify", "--strict", binary)
    run(root, "lipo", binary, "-verify_arch", "x86_64")
    return binary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, help="read all archives and Highball patches offline")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--output", type=Path, help="new file for the verified driver")
    mode.add_argument("--check-only", action="store_true", help="run the patch and regression checks only")
    args = parser.parse_args()
    if args.output and args.output.exists():
        parser.error(f"output already exists: {args.output}")
    manifest = json.loads((COMPONENT / "component.json").read_text())
    revision = manifest["upstreamSource"].rsplit("/", 1)[1]
    with tempfile.TemporaryDirectory(prefix="tannin-mvk-") as tmp:
        root = Path(tmp).resolve()
        extract(root, "mvk", revision, args.cache)
        prepare(root, manifest, args.cache)
        if not args.check_only:
            binary = build(root, revision, args.cache)
            verify(binary, manifest["sha256"])
            with binary.open("rb") as source, args.output.open("xb") as target:
                shutil.copyfileobj(source, target)
            print(f'Verified {manifest["sha256"]}  {args.output}')


if __name__ == "__main__":
    main()
