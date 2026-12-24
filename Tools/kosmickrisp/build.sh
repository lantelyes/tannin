#!/bin/bash
# Builds Mesa's KosmicKrisp driver and Khronos's Vulkan loader for x86_64, the kind Wine can load under
# Rosetta, and packs them as one archive.
#
#   Tools/kosmickrisp/build.sh <empty work folder> <output folder>
#
# Needs an Apple Silicon Mac with Xcode 26 or newer, Python 3.10 or newer, and from Homebrew:
#   cmake ninja pkgconf bison flex llvm libclc spirv-llvm-translator spirv-tools
# None of those end up in the archive. See README.md.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd -P)"
# shellcheck source=Tools/kosmickrisp/pins.sh
source "$here/pins.sh"

[ $# = 2 ] || { echo "usage: build.sh <empty work folder> <output folder>" >&2; exit 64; }
mkdir -p "$1" "$2"
work="$(cd "$1" && pwd -P)"
out="$(cd "$2" && pwd -P)"
[ -z "$(ls -A "$work")" ] || { echo "error: $work is not empty" >&2; exit 1; }
[ "$(uname -sm)" = "Darwin arm64" ] || { echo "error: this needs an Apple Silicon Mac" >&2; exit 1; }

brew="$(brew --prefix)"
export MACOSX_DEPLOYMENT_TARGET="$macos_minimum"
# Nothing from the caller's shell may choose compilers or flags.
unset CC CXX OBJC CFLAGS CXXFLAGS OBJCFLAGS CPPFLAGS LDFLAGS PKG_CONFIG_PATH PKG_CONFIG_LIBDIR

say() { printf '\n==> %s\n' "$*"; }

fetch() { # <folder> <url> <commit>
  git init -q "$work/$1"
  git -C "$work/$1" fetch -q --depth 1 "$2" "$3"
  git -C "$work/$1" checkout -q --detach FETCH_HEAD
  [ "$(git -C "$work/$1" rev-parse HEAD)" = "$3" ] || { echo "error: $1 is not at $3" >&2; exit 1; }
}

say "Sources"
fetch mesa "$mesa_url" "$mesa_commit"
fetch loader "$loader_url" "$loader_commit"
fetch headers "$headers_url" "$headers_commit"
for patch in "$here"/patches/*.patch; do
  git -C "$work/mesa" apply "$patch"
  echo "applied $(basename "$patch")"
done

say "Python packages"
python3 -m venv "$work/python"
"$work/python/bin/pip" install -q --disable-pip-version-check -r "$here/requirements.txt"
export PATH="$work/python/bin:$brew/opt/bison/bin:$brew/opt/flex/bin:$brew/bin:$PATH"

# The parts of Mesa that are off in both builds below.
mesa_options=(
  --wrap-mode=nodownload --buildtype=release --libdir=lib
  -Dplatforms=macos -Dvulkan-drivers=kosmickrisp -Dgallium-drivers= -Dvulkan-layers= -Dopengl=false
  -Degl=disabled -Dgbm=disabled -Dglx=disabled -Dgles1=disabled -Dgles2=disabled
  -Dzstd=disabled -Dxmlconfig=disabled -Dexpat=disabled -Dbuild-tests=false
)

# Mesa turns the driver's own shaders into Metal code with three programs of its own, and those need LLVM.
# They run on this Mac during the build, so they are built for it, against Homebrew's LLVM.
say "Mesa's shader compilers, for this Mac"
cat > "$work/tools.ini" <<EOF
[binaries]
llvm-config = '$brew/opt/llvm/bin/llvm-config'
EOF
PKG_CONFIG_PATH="$brew/opt/spirv-llvm-translator/lib/pkgconfig:$brew/lib/pkgconfig:$brew/share/pkgconfig" \
  meson setup "$work/tools-build" "$work/mesa" --native-file "$work/tools.ini" "${mesa_options[@]}" \
    -Dllvm=enabled -Ddraw-use-llvm=false -Dmesa-clc=enabled -Dprecomp-compiler=enabled
ninja -C "$work/tools-build" src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/kosmickrisp/clc/kk_clc

# The driver links nothing but macOS. SPIRV-Tools would only add debug printing, so it stays out, and an empty
# pkg-config path keeps Homebrew's arm64 libraries from being found.
say "KosmicKrisp, for x86_64"
flags="'-ffile-prefix-map=$work/=', '-mmacosx-version-min=$macos_minimum'"
cat > "$work/x86_64.ini" <<EOF
[binaries]
c = ['/usr/bin/clang', '-arch', 'x86_64']
cpp = ['/usr/bin/clang++', '-arch', 'x86_64']
objc = ['/usr/bin/clang', '-arch', 'x86_64']
objcpp = ['/usr/bin/clang++', '-arch', 'x86_64']
ar = '/usr/bin/ar'
strip = '/usr/bin/strip'
pkg-config = '$brew/bin/pkg-config'

[built-in options]
c_args = [$flags]
cpp_args = [$flags]
objc_args = [$flags]
objcpp_args = [$flags]

[properties]
needs_exe_wrapper = true
pkg_config_libdir = ['$work/no-packages']

[host_machine]
system = 'darwin'
subsystem = 'macos'
kernel = 'xnu'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
EOF
cat > "$work/built-tools.ini" <<EOF
[binaries]
mesa_clc = '$work/tools-build/src/compiler/clc/mesa_clc'
vtn_bindgen2 = '$work/tools-build/src/compiler/spirv/vtn_bindgen2'
kk_clc = '$work/tools-build/src/kosmickrisp/clc/kk_clc'
EOF
meson setup "$work/driver-build" "$work/mesa" \
  --cross-file "$work/x86_64.ini" --native-file "$work/built-tools.ini" "${mesa_options[@]}" \
  --prefix=/usr/local -Db_ndebug=true \
  -Dllvm=disabled -Dspirv-tools=disabled -Dmesa-clc=system -Dprecomp-compiler=system
ninja -C "$work/driver-build"

say "Vulkan loader, for x86_64"
cmake -S "$work/headers" -B "$work/headers-build" -G Ninja -DCMAKE_INSTALL_PREFIX="$work/headers-installed"
cmake --install "$work/headers-build"
cmake -S "$work/loader" -B "$work/loader-build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_SYSTEM_NAME=Darwin -DCMAKE_SYSTEM_PROCESSOR=x86_64 \
  -DCMAKE_OSX_ARCHITECTURES=x86_64 -DCMAKE_OSX_DEPLOYMENT_TARGET="$macos_minimum" \
  -DCMAKE_C_FLAGS="-ffile-prefix-map=$work/=" -DBUILD_TESTS=OFF \
  -DCMAKE_INSTALL_PREFIX=/usr/local -DCMAKE_INSTALL_SYSCONFDIR=/etc \
  -DVULKAN_HEADERS_INSTALL_DIR="$work/headers-installed" -DCMAKE_PREFIX_PATH="$work/headers-installed"
cmake --build "$work/loader-build"

say "Package"
package="$work/package/kosmickrisp"
mkdir -p "$package/lib" "$package/share/vulkan/icd.d" "$package/share/licenses/mesa" "$package/share/licenses/vulkan-loader"
cp -L "$work/driver-build/src/kosmickrisp/vulkan/libvulkan_kosmickrisp.dylib" "$package/lib/"
cp -L "$work/loader-build/loader/libvulkan.1.dylib" "$package/lib/"
cp "$work/mesa/docs/license.rst" "$work/mesa/licenses/MIT" "$package/share/licenses/mesa/"
cp "$work/loader/LICENSE.txt" "$package/share/licenses/vulkan-loader/"
# Mesa's own manifest, for its Vulkan version, with a path that holds wherever the folder is put.
python3 - "$work/driver-build/src/kosmickrisp/vulkan/kosmickrisp_mesa_icd.x86_64.json" \
  "$package/share/vulkan/icd.d/kosmickrisp_icd.json" <<'EOF'
import json, sys
manifest = json.load(open(sys.argv[1]))
manifest["ICD"]["library_path"] = "../../../lib/libvulkan_kosmickrisp.dylib"
with open(sys.argv[2], "w") as file:
    json.dump(manifest, file, indent=4, sort_keys=True)
    file.write("\n")
EOF
for library in "$package"/lib/*.dylib; do
  chmod 755 "$library"
  strip -x "$library"
  install_name_tool -id "@rpath/$(basename "$library")" "$library"
  codesign --force --sign - --timestamp=none --identifier "$(basename "$library" .dylib)" "$library"
done

{
  echo "Mesa $(cat "$work/mesa/VERSION") $mesa_commit"
  for patch in "$here"/patches/*.patch; do echo "  with $(basename "$patch") $(shasum -a 256 "$patch" | cut -d' ' -f1)"; done
  echo "Vulkan-Loader $loader_commit"
  echo "Vulkan-Headers $headers_commit"
  echo "Built by Tools/kosmickrisp in https://github.com/lantelyes/tannin"
} > "$package/SOURCE.txt"
{
  sw_vers
  xcodebuild -version
  echo "SDK $(xcrun --show-sdk-version)"
  /usr/bin/clang --version | head -1
  brew list --versions cmake ninja pkgconf bison flex llvm libclc spirv-llvm-translator spirv-tools
  "$work/python/bin/pip" freeze --disable-pip-version-check
} > "$out/build-tools.txt"

# Fixed order, owner and dates, so the same files always make the same archive.
python3 - "$work/package" "$out/kosmickrisp-x86_64.tar.xz" <<'EOF'
import os, sys, tarfile
root, archive = sys.argv[1:]
def plain(entry):
    entry.uid = entry.gid = entry.mtime = 0
    entry.uname = entry.gname = ""
    entry.mode = 0o755 if entry.isdir() or entry.name.endswith(".dylib") else 0o644
    return entry
paths = sorted(os.path.relpath(os.path.join(folder, name), root)
               for folder, folders, files in os.walk(root) for name in folders + files)
with tarfile.open(archive, "w:xz", preset=9) as tar:
    for path in paths:
        tar.add(os.path.join(root, path), path, recursive=False, filter=plain)
EOF
cd "$out"
shasum -a 256 kosmickrisp-x86_64.tar.xz | tee kosmickrisp-x86_64.tar.xz.sha256
stat -f '%z bytes' kosmickrisp-x86_64.tar.xz
