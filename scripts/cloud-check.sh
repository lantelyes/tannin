#!/bin/bash
# Runs each tool a cloud machine needs for Tannin on a small real job. Leaves the repository unchanged.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
failed=0
check() {
  local name="$1"; shift
  if "$@" > "$work/log" 2>&1; then echo "ok    $name"; else echo "FAIL  $name"; tail -5 "$work/log"; failed=1; fi
}

syntax()   { find Sources Tests -name '*.swift' -print0 | xargs -0 swiftc -frontend -parse -parse-as-library; }
notes()    { cp -r docs CHANGELOG.md "$work/" && swift scripts/make-notes.swift site \
               --changelog "$work/CHANGELOG.md" --docs "$work/docs" && test -s "$work/docs/whats-new.html"; }
detours()  { x86_64-w64-mingw32-gcc -c -Os -ffreestanding Tools/ntdll-patch/detour.c -o "$work/64.o" &&
             i686-w64-mingw32-gcc -c -Os -ffreestanding -DFLAGS_SLOT=0 -DFLAGS_BIT=0 -DLOAD_PATH_SLOT=0 \
               Tools/ntdll-patch/detour32.c -o "$work/32.o"; }
smoke()    { x86_64-w64-mingw32-gcc Tools/smoke/d3d12smoke.c -o "$work/smoke.exe" -ld3d12 -ldxgi -ldxguid -luuid; }
resolver() { python3 -c 'from capstone import Cs, CS_ARCH_X86, CS_MODE_64
assert next(Cs(CS_ARCH_X86, CS_MODE_64).disasm(b"\xc3", 0)).mnemonic == "ret"'; }
page()     { cat > "$work/page.js" <<'JS'
const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(), p = await b.newPage();
  await p.goto('file://' + process.argv[2]);
  if (!(await p.title()).includes('Tannin')) throw new Error('wrong page');
  await p.screenshot({ path: process.argv[3] });
  await b.close();
})().catch(e => { console.error(e); process.exit(1); });
JS
             node "$work/page.js" "$PWD/docs/index.html" "$work/site.png" && test -s "$work/site.png"; }
github()   { gh api repos/lantelyes/tannin/actions/workflows/tests.yml --jq .state | grep -qx active; }

check "Swift reads every source file"        syntax
check "Release notes and website pages"      notes
check "Windows compilers build the detours"  detours
check "Direct3D 12 test program compiles"    smoke
check "Disassembler for the patch resolver"  resolver
check "Shell scripts pass shellcheck"        shellcheck -S warning scripts/*.sh Tools/ntdll-patch/*.sh
check "Browser opens the website"            page
check "GitHub reachable, Mac tests enabled"  github
[ "$failed" = 0 ] && echo "Everything works. App builds and tests run on GitHub's Mac, through a pull request."
exit "$failed"
