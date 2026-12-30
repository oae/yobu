#!/usr/bin/env bash
# Builds Yobu for Windows 10 and 11 into build/windows/: its programs, and Yobu-Setup.exe, the one file that a person needs.
# Runs on Linux as well. On Windows, in Git's bash, what only Linux can make has to be there already: build/plugins,
# pkg/base/shipped.blood (both scripts/build-plugins.sh) and pkg/daemon/native/reader.img (scripts/build-plug-windows.sh reader).
# $LIB and $INCLUDE say where the libraries and headers of Microsoft's C++ tools and of the Windows SDK are, as
# Visual Studio sets them. Needs clang, lld, llvm, cmake, ninja python3 and zstd besides.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${LIB:?says where the libraries of the Windows SDK are}" "${INCLUDE:?says where the headers of the Windows SDK are}"
export BLOOD_QUERY_V2_COLD=${BLOOD_QUERY_V2_COLD-1} BLOOD_TOOLCHAIN_AUTO=0
command -v blood >/dev/null 2>&1 || PATH="$HOME/.blood/bin:$PATH"
out=build/windows
mkdir -p "$out"

scripts/build-ncnn.sh windows
blood pkg fetch
[[ ${OS:-} == Windows_NT ]] || scripts/build-plugins.sh
scripts/build-plug-windows.sh
for name in daemon shelf lens link; do
  file=yobu-$name; [[ $name != daemon ]] || file=yobu
  blood build "yobu.$name.main" --opt s --target windows-x64 -o "$out/$file.exe"
done

# The box: for each file its name and its content, each after its length in four bytes. zstd's window at 19 is one that Blood's reader takes.
stage="$out/files"
rm -rf "$stage"
mkdir -p "$stage/licenses" "$stage/settings"
cp "$out"/yobu{,-shelf,-lens,-link,-plug}.exe "$stage/"
cp -r build/plugins "$stage/"
cp config.default.toml "$stage/settings/config.toml"
cp LICENSE "$stage/licenses/YOBU.txt"
cp THIRD_PARTY_NOTICES.md docs/licenses/* "$stage/licenses/"
cp pkg/store/native/LICENSE.txt "$stage/licenses/SQLCIPHER.txt"
cp pkg/lens/models/LICENSE-ncnn.txt "$stage/licenses/NCNN.txt"
python3 -I - "$stage" <<'END' | zstd -19 -T0 --quiet --force -o pkg/setup/native/files.zst
import os, sys
top, out = sys.argv[1], sys.stdout.buffer
for folder, _, names in sorted(os.walk(top)):
    for name in sorted(names):
        path = os.path.join(folder, name)
        with open(path, "rb") as f: content = f.read()
        for part in (os.path.relpath(path, top).replace(os.sep, "/").encode(), content):
            out.write(len(part).to_bytes(4, "big") + part)
END
blood build yobu.setup.main --opt s --target windows-x64 -o "$out/Yobu-Setup.exe"
rm pkg/setup/native/files.zst
ls -l "$out"/*.exe
