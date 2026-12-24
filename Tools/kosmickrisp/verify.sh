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

/usr/bin/clang -arch x86_64 -Wall -Wextra -Werror -I"$headers" "$here/probe.c" -o "$scratch/probe"
echo "== From a Mac program, under Rosetta"
result=0
(cd / && env VK_DRIVER_FILES="$manifest" "$scratch/probe" "$loader" "$driver") || result=$?
case $result in 0 | 2) ;; *) echo "FAIL  the probe ended with $result"; exit 1 ;; esac
[ -n "$wine" ] || exit $result

echo "== From a Windows program, through Wine"
x86_64-w64-mingw32-gcc -Wall -Wextra -Werror -I"$headers" "$here/probe.c" -o "$scratch/probe.exe"
export WINEPREFIX="$scratch/prefix" WINEDLLOVERRIDES="mscoree,mshtml=d"
WINEDEBUG=-all limit 300 "$wine/wine64" wineboot -u > /dev/null 2>&1 || echo "note  wineboot ended with $?"
code=0
# The same three variables Tannin sets.
(cd / && WINEDEBUG=err+vulkan CX_LIBVULKAN="$loader" CX_ACTIVE_GRAPHICS_BACKEND=wined3d VK_DRIVER_FILES="$manifest" \
  limit 120 "$wine/wine64" "$scratch/probe.exe" 2> "$scratch/wine.log") || code=$?
WINEDEBUG=-all "$wine/wineserver" -k || true
grep vulkan "$scratch/wine.log" || true
grep -qF "Using $loader" "$scratch/wine.log" || { echo "FAIL  Wine did not take this Vulkan loader"; exit 1; }
if [ $code = 2 ]; then
  grep -q "Failed to enumerate physical devices, res -3" "$scratch/wine.log" || { echo "FAIL  Wine stopped for another reason"; exit 1; }
  echo "ok    Wine loaded the driver and asked it for a GPU"
fi
# Wine has to get exactly as far as the Mac program did.
[ $code = "$result" ] || { echo "FAIL  the probe ended with $code in Wine and $result outside it"; exit 1; }
exit $result
