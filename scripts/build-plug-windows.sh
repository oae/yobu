#!/usr/bin/env bash
# Builds build/windows/yobu-plug.exe, the process that a plugin runs in on Windows, and the image that reads a plugin.json in there
# (pkg/daemon/native/reader.img, which goes into yobu.exe). scripts/build-windows.sh runs it and says what has to be there. An image is
# made on Linux only: `build-plug-windows.sh reader` makes nothing but that one there, without Microsoft's files, and on Windows it has to
# be there already.
set -euo pipefail
cd "$(dirname -- "${BASH_SOURCE[0]}")/.."
export BLOOD_TOOLCHAIN_AUTO=0
out=build/windows
mkdir -p "$out"
# Whether the code of an image has no bytes in it that are an instruction which asks the system for something.
clean() {
  python3 -I -c 'import re, struct, sys
image = open(sys.argv[1], "rb").read()
code, data = struct.unpack_from("<2I", image, 12)
sys.exit(bool(re.compile(rb"\x0f[\x05\x34]|\xcd[\x2d\x2e]").search(image, 16384 + code, 16384 + data)))' "$1"
}

if [[ ${1:-} != reader ]]; then
system=()
IFS=';' read -ra dirs <<<"$INCLUDE"
for dir in "${dirs[@]}"; do system+=(-isystem "$dir"); done
IFS=';' read -ra dirs <<<"$LIB"
for dir in "${dirs[@]}"; do system+=("-L$dir"); done
# No C runtime: nothing may stand in it that is not in this one file. The page that stays must not know how to ask Windows for anything.
clang --no-default-config --target=x86_64-pc-windows-msvc -fuse-ld=lld -std=c23 -O2 -march=x86-64 -mgeneral-regs-only -Wall -Wextra -Werror -ffreestanding \
  -fno-stack-protector -fno-jump-tables -mno-stack-arg-probe -isystem "$(clang -print-resource-dir)/include" "${system[@]}" -nostdlib \
  pkg/plug/native/windows.c -o "$out/yobu-plug.exe" -lkernel32 -Wl,/entry:begin_here,/subsystem:windows,/dependentloadflag:0x800
fi

if [[ ${OS:-} != Windows_NT ]]; then
BLOOD_LIBLLVM=0 BLOOD_CC="$PWD/kit/clang" blood build yobu.reader --emit staticlib --target linux-x64 -o "$out/reader.a"
# As `yobu plugin build` does: a distance that the linker writes down can have the bytes of a system call by chance, and in another order
# the distances are others.
for order in {0..15}; do
  shuffle=(); ((order == 0)) || shuffle=("-Wl,--shuffle-sections=*=$order")
  clang --no-default-config --target=x86_64-linux-gnu -march=x86-64-v3 -mno-red-zone -std=gnu17 -O2 -fPIC -ffreestanding -fno-stack-protector \
    -fno-asynchronous-unwind-tables -fvisibility=hidden kit/image.c "$out/reader.a" -shared -nostdlib -fuse-ld=lld \
    -Wl,-Bsymbolic,--gc-sections,--build-id=none,-s,--exclude-libs,ALL,--no-eh-frame-hdr -Wl,-z,defs,-z,separate-loadable-segments,-z,max-page-size=16384 \
    -Wl,-e,yobu_image "${shuffle[@]}" -o "$out/reader.elf"
  python3 -I scripts/e2e/image.py "$out/reader.elf" pkg/daemon/native/reader.img
  ! clean pkg/daemon/native/reader.img || break
done
rm "$out/reader.a" "$out/reader.elf"
fi
clean pkg/daemon/native/reader.img || { echo "reader.img has the bytes of a system call in it" >&2; exit 1; }
[[ ${1:-} != reader ]] || exit 0
python3 -I - "$out/yobu-plug.exe" <<'END'
import re, struct, sys
way = re.compile(rb"\x0f[\x05\x34]|\xcd[\x2d\x2e]")
exe = open(sys.argv[1], "rb").read()
# The last section is `.last`, and its last page the one that stays.
at = exe.index(b".last\0\0\0")
size, _, raw, start = struct.unpack_from("<4I", exe, at + 8)
assert size % 4096 == 0 and not way.search(exe, start + size - 4096, start + size) and exe[start + size - 4098:start + size - 4096] == b"\x0f\x05", "the last page of yobu-plug.exe is not as it has to be"
END
