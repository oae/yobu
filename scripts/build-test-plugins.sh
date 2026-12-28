#!/usr/bin/env bash
# Builds what the tests of the daemon, of pkg/looks and scripts/e2e.sh run into build/test-plugins: the plugins of kit/,
# scripts/e2e/odd and scripts/e2e/nosy with `yobu plugin build`, as their authors do, and hostile ones that Yobu's kit would refuse.
# Needs build/yobu and build/yobu-plug, blood, clang and lld.
set -euo pipefail

cd "$(dirname -- "${BASH_SOURCE[0]}")/.."
command -v blood >/dev/null || export PATH="$HOME/.blood/bin:$PATH"
out=build/test-plugins
for plugin in kit/tool kit/look scripts/e2e/odd scripts/e2e/nosy; do build/yobu plugin build "$plugin" --to "$out/${plugin##*/}"; done

# A new plugin is the sample, and in another folder the same bytes come out of it.
work=$(mktemp -d)
trap 'rm -r -- "${work:?}"' EXIT
build/yobu plugin new "$work/new" >/dev/null
diff -r --exclude=.gitignore kit/tool "$work/new"
(cd "$work/new" && "$OLDPWD/build/yobu" plugin build >/dev/null)
diff -r "$out/tool" "$work/new/build"

hostile() { # NAME, options for the compiler
  local name=$1 cpu target
  shift
  mkdir -p "$out/$name"
  for cpu in x64 arm64; do
    [[ $cpu == x64 ]] && target=x86_64-linux-gnu || target=aarch64-linux-gnu
    "${BLOOD_CC:-clang}" --no-default-config --target=$target -std=gnu17 -O1 -fPIC -ffreestanding -fno-stack-protector -fno-asynchronous-unwind-tables \
      -fvisibility=hidden -Wall -Wextra "$@" scripts/e2e/hostile.c -shared -nostdlib -fuse-ld=lld -Wl,-Bsymbolic,--build-id=none,-s,-e,yobu_image \
      -Wl,-z,defs,-z,separate-loadable-segments,-z,max-page-size=16384 -o "$out/$name/$cpu.elf"
    python3 -I scripts/e2e/image.py "$out/$name/$cpu.elf" "$out/$name/$cpu.img"
  done
}
hostile hostile
# Its first instruction makes a file.
hostile first '-DFIRST="/tmp/made-by-a-plugin"'
hostile registers -DREGISTERS
