#!/usr/bin/env bash
# Builds build/yobu-plug, which runs plugins, and first fetches the JavaScript engine for it: QuickJS-ng as it is
# released, in one file, nothing changed in it. That goes into pkg/plug/engine (git-ignored).
# `blood build` cannot make a static program, so it makes an archive and gcc links it with native/host.c.
# Needs blood, curl, cmake, gcc and the C library's static archive (Fedora: glibc-static).
set -euo pipefail

VERSION=0.19.0
SHA256=755a7a2f1c432402e31d7b7e903be09ce30d73a3be6ed4c9f219e1c0621946c7
URL="https://github.com/quickjs-ng/quickjs/releases/download/v$VERSION/quickjs-amalgam.zip"

cd "$(dirname -- "${BASH_SOURCE[0]}")/.."
export BLOOD_QUERY_V2_COLD=1 BLOOD_TOOLCHAIN_AUTO=0
engine=pkg/plug/engine
if [[ ! -e $engine/.from-$SHA256 ]]; then
  rm -rf "$engine"
  mkdir -p "$engine"
  curl --fail --silent --show-error --location --proto '=https' --output "$engine/engine.zip" "$URL"
  echo "$SHA256  $engine/engine.zip" | sha256sum --check --status || { echo "QuickJS source has the wrong checksum" >&2; exit 1; }
  (cd "$engine" && cmake -E tar xf engine.zip quickjs-amalgam.c quickjs.h)
  rm "$engine/engine.zip"
  touch "$engine/.from-$SHA256"
fi

mkdir -p build
blood build pkg/plug --emit staticlib --opt s -o build/yobu-plug.a
gcc -std=gnu11 -O2 -Wall -Wextra -fPIE -static-pie -fstack-protector-strong -fstack-clash-protection \
  -ffunction-sections -fdata-sections pkg/plug/native/host.c build/yobu-plug.a -lm \
  -Wl,--gc-sections -Wl,-z,relro,-z,now,-z,noexecstack -Wl,--build-id=none -s -o build/yobu-plug
rm build/yobu-plug.a
