#!/bin/bash
# Prepares a Claude Code cloud machine (Ubuntu 24.04, x86_64) for work on Tannin.
# Installs tools only: it reads no secrets and changes nothing in the repository.
set -euo pipefail
[ "$(uname -s)" = Linux ] || { echo "cloud-setup.sh is for cloud machines, not the Mac"; exit 1; }

# The same Swift as GitHub's Mac runner, from the official Docker image, pinned by hash.
swift_layer=5959da979119267ea388f1970444444edc4b750361f3d6f4d874bfd1e44d6848   # swift:6.3.3-noble, linux/amd64
swift_home=/opt/swift-6.3.3

install_swift() {
  [ -x "$swift_home/usr/bin/swift" ] && return
  local token tmp
  tmp="$(mktemp -d)"
  token="$(curl -fsS 'https://auth.docker.io/token?service=registry.docker.io&scope=repository:library/swift:pull' \
    | python3 -c 'import json, sys; print(json.load(sys.stdin)["token"])')"
  curl -fsSL --retry 3 -H "Authorization: Bearer $token" -o "$tmp/swift.tgz" \
    "https://registry-1.docker.io/v2/library/swift/blobs/sha256:$swift_layer"
  echo "$swift_layer  $tmp/swift.tgz" | sha256sum -c -
  mkdir -p "$swift_home"
  tar xzf "$tmp/swift.tgz" -C "$swift_home"
  rm -rf "$tmp"
  ln -sf "$swift_home/usr/bin/swift" "$swift_home/usr/bin/swiftc" /usr/local/bin/
}

install_packages() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  # mingw-w64: the ntdll detours and the Direct3D 12 test program. capstone: resolve.py.
  apt-get install -y -qq mingw-w64 python3-capstone shellcheck libxml2-utils > /dev/null
}

install_swift & swift_job=$!
install_packages & apt_job=$!
wait "$swift_job"
wait "$apt_job"
echo "Tannin cloud tools are installed."
