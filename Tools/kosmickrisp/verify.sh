#!/bin/bash
# Checks an archive from build.sh.
#
#   Tools/kosmickrisp/verify.sh <archive> <folder with the Vulkan headers> [folder with Wine's bin]
#
# With a third argument it also loads the driver the way a Windows game does, through that Wine. That part needs
# x86_64-w64-mingw32-gcc. Ends with 0 if all is well, 1 if not, and 2 if all is well but this Mac has no GPU
# that KosmicKrisp can use, so nothing was drawn.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd -P)"
archive="$1" headers="$2" wine="${3:-}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
# A space, because Tannin keeps it under "Application Support".
mkdir "$scratch/with a space"
/usr/bin/tar -xf "$archive" -C "$scratch/with a space"
root="$scratch/with a space/kosmickrisp"
loader="$root/lib/libvulkan.1.dylib" driver="$root/lib/libvulkan_kosmickrisp.dylib"
manifest="$root/share/vulkan/icd.d/kosmickrisp_icd.json"
# The files Tannin looks for.
for file in "$loader" "$driver" "$manifest"; do
  [ -f "$file" ] || { echo "FAIL  no ${file#"$root"/}"; exit 1; }
done
if grep -q 'is_portability_driver.*true' "$manifest"; then echo "FAIL  Wine would not be shown this driver"; exit 1; fi

echo "== The libraries"
for library in "$loader" "$driver"; do
  name="$(basename "$library")"
  [ "$(lipo -archs "$library")" = x86_64 ] || { echo "FAIL  $name is not x86_64 alone"; exit 1; }
  codesign --verify --strict "$library"
  outside="$(otool -L "$library" | tail -n +3 | awk '{print $1}' | grep -Ev '^(/usr/lib|/System/Library)/' || true)"
  [ -z "$outside" ] || { echo "FAIL  $name needs $outside"; exit 1; }
  if otool -l "$library" | grep -q LC_RPATH; then echo "FAIL  $name has a search path"; exit 1; fi
  minimum="$(otool -l "$library" | awk '$1 == "minos" {print $2}')"
  [ "$minimum" = 26.0 ] || { echo "FAIL  $name needs macOS $minimum"; exit 1; }
  if strings -a "$library" | grep -E '/opt/homebrew|/Users/|/private/'; then echo "FAIL  $name names this Mac's folders"; exit 1; fi
  echo "ok    $name is x86_64, signed, for macOS $minimum, and needs only macOS"
done

limit() { perl -e 'alarm shift; exec @ARGV or die' "$@"; } # <seconds> <command...>

result=0
run() { # <what> <command...>
  local code=0
  echo "== $1"
  shift
  (cd / && "$@") || code=$?
  case $code in
    0) ;;
    2) result=2 ;;
    *) echo "FAIL  it ended with $code"; exit 1 ;;
  esac
}

/usr/bin/clang -arch x86_64 -Wall -Wextra -Werror -I"$headers" "$here/probe.c" -o "$scratch/probe"
run "From a Mac program, under Rosetta" env VK_DRIVER_FILES="$manifest" "$scratch/probe" "$loader" "$driver"

if [ -n "$wine" ]; then
  x86_64-w64-mingw32-gcc -Wall -Wextra -Werror -I"$headers" "$here/probe.c" -o "$scratch/probe.exe"
  export WINEPREFIX="$scratch/prefix" WINEDLLOVERRIDES="mscoree,mshtml=d" WINEDEBUG=-all
  echo "== Setting up Wine"
  limit 300 "$wine/wine64" wineboot -u > /dev/null 2>&1 || echo "note  wineboot ended with $?"
  # The same three variables Tannin sets.
  run "From a Windows program, through Wine" limit 120 env CX_LIBVULKAN="$loader" CX_ACTIVE_GRAPHICS_BACKEND=wined3d \
    VK_DRIVER_FILES="$manifest" "$wine/wine64" "$scratch/probe.exe"
  "$wine/wineserver" -k || true
fi
exit $result
