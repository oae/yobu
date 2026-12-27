#!/usr/bin/env bash
# Builds build/yobu-plug, which runs plugins. `blood build` cannot make a static program, so it makes an archive and gcc
# links it with native/host.c and native/last.c. Needs blood, gcc and the C library's static archive (Fedora: glibc-static).
# YOBU_QUIET=1: with a core of its own and a processor that does not guess, which costs time (QUIET in native/host.c).
set -euo pipefail

cd "$(dirname -- "${BASH_SOURCE[0]}")/.."
export BLOOD_QUERY_V2_COLD=1 BLOOD_TOOLCHAIN_AUTO=0
mkdir -p build
blood build pkg/plug --emit staticlib --opt s -o build/yobu-plug.a
warn=(-std=gnu11 -Wall -Wextra)
gcc "${warn[@]}" -O2 -fPIE -ffreestanding -mgeneral-regs-only -fno-stack-protector -fno-tree-loop-distribute-patterns -fno-jump-tables -fcf-protection=none \
  -c pkg/plug/native/last.c -o build/last.o
# It runs when the rest of the program is gone, so it may not call any of it.
[[ -z $(nm --undefined-only build/last.o) ]] || { echo "native/last.c needs something from outside" >&2; exit 1; }
gcc "${warn[@]}" -O2 -fPIE -static-pie -fstack-protector-strong -fstack-clash-protection -ffunction-sections -fdata-sections \
  -DQUIET="${YOBU_QUIET:-0}" pkg/plug/native/host.c build/last.o build/yobu-plug.a -lm \
  -Wl,--gc-sections -Wl,-z,relro,-z,now,-z,noexecstack -Wl,--build-id=none -s -o build/yobu-plug
rm build/yobu-plug.a build/last.o
