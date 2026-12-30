#!/usr/bin/env bash
# Builds the reduced static ncnn that pkg/lens links: only the layers its three models use, fp32,
# one thread, no Vulkan. Output (git-ignored): pkg/lens/lib/{libncnn,libstdcxxs,libgccehs}.a
# `build-ncnn.sh windows` builds pkg/lens/lib/windows/ncnn.lib instead, with clang and Microsoft's files, whose folders stand in
# $INCLUDE as Visual Studio sets it (scripts/build-windows.sh). `build-ncnn.sh mac` builds pkg/lens/lib/libncnn.a on a Mac.
# Needs curl, cmake, ninja and g++. YOBU_JOBS limits the parallel jobs; YOBU_NCNN_DIR moves the work folder.
set -euo pipefail

VERSION=20261020
SHA256=699d9acc67489eee0993a551ca1ebc247bbf0f4e33babe1dec810e6a9a52b988
URL="https://github.com/Tencent/ncnn/releases/download/$VERSION/ncnn-$VERSION-full-source.zip"

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${YOBU_NCNN_DIR:-$root/build/ncnn}
lib="$root/pkg/lens/lib" # Blood links libraries only from inside the package
for_windows=; [[ ${1:-} != windows ]] || { for_windows=1; lib="$lib/windows"; work="$work-windows"; }
for_mac=; [[ ${1:-} != mac ]] || for_mac=1
sum() { if [[ $for_mac ]]; then shasum --algorithm 256 "$@"; else sha256sum "$@"; fi; }
stamp="$lib/.built-$VERSION-$(sum "${BASH_SOURCE[0]}" | cut -c1-16)-$(uname -m)"
[[ -e $stamp ]] && exit 0

mkdir -p "$work"
zip="$work/ncnn-$VERSION.zip"
if ! echo "$SHA256  $zip" | sum --check --status 2>/dev/null; then
  curl --fail --silent --show-error --location --proto '=https' --output "$zip.part" "$URL"
  echo "$SHA256  $zip.part" | sum --check --status || { echo "ncnn source has the wrong checksum" >&2; exit 1; }
  mv "$zip.part" "$zip"
fi
rm -rf "$work/src" "$work/obj"
if [[ $for_windows ]]; then rm -rf "$lib"; else rm -f "$lib"/*.a "$lib"/.built-*; fi
mkdir -p "$work/src" "$lib"
(cd "$work/src" && cmake -E tar xf "$zip")

# Everything off, then the layers named in pkg/lens/models/*.param and the ones ncnn builds them from.
keep=" binaryop cast clip concat convolution convolutiondepthwise crop deconvolution flatten gemm hardsigmoid hardswish innerproduct input interp layernorm mish multiheadattention packing padding permute pooling relu reshape sigmoid softmax split squeeze swish "
flags=()
while read -r layer; do
  [[ $keep == *" $layer "* ]] && on=ON || on=OFF
  flags+=("-DWITH_LAYER_$layer=$on")
done < <(sed -nE 's/^ncnn_add_layer\(([A-Za-z0-9]+).*/\1/p' "$work/src/src/CMakeLists.txt" | tr '[:upper:]' '[:lower:]')

((${#flags[@]} > 100)) || { echo "ncnn's layer list was not found" >&2; exit 1; }

# x86-64-v3 or plain Armv8 NEON, which is what Blood's own programs need; nothing newer.
for option in AVX512 AVXVNNI AVXVNNIINT8 AVXVNNIINT16 AVXNECONVERT XOP FMA4 \
  ARM82 ARM82DOT ARM82FP16FML ARM84BF16 ARM84I8MM ARM86SVE \
  RUNTIME_CPU VULKAN OPENMP INT8 BF16 BENCHMARK PIXEL PIXEL_ROTATE PIXEL_AFFINE PIXEL_DRAWING \
  BUILD_TOOLS BUILD_EXAMPLES BUILD_TESTS BUILD_BENCHMARK; do
  flags+=("-DNCNN_$option=OFF")
done

how=(-DCMAKE_CXX_FLAGS="-ffunction-sections -fdata-sections" -DCMAKE_POSITION_INDEPENDENT_CODE=ON)
if [[ $for_windows ]]; then
  # clang's own headers come first: Microsoft's immintrin.h knows nothing of clang's switches for processors.
  { echo 'set(CMAKE_SYSTEM_NAME Windows)'; echo 'set(CMAKE_SYSTEM_PROCESSOR AMD64)'
    echo 'set(CMAKE_C_COMPILER clang)'; echo 'set(CMAKE_CXX_COMPILER clang++)'; echo 'set(CMAKE_AR llvm-ar)'
    echo 'set(CMAKE_C_COMPILER_TARGET x86_64-pc-windows-msvc)'; echo 'set(CMAKE_CXX_COMPILER_TARGET x86_64-pc-windows-msvc)'
    echo 'set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)'; echo 'set(CMAKE_MSVC_RUNTIME_LIBRARY MultiThreadedDLL)'
    echo 'set(CMAKE_C_FLAGS_INIT "$ENV{YOBU_CC_FLAGS}")'; echo 'set(CMAKE_CXX_FLAGS_INIT "$ENV{YOBU_CC_FLAGS}")'; } >"$work/windows.cmake"
  own=$(clang -print-resource-dir)
  YOBU_CC_FLAGS="-isystem \"${own//\\//}/include\""
  IFS=';' read -ra dirs <<<"$INCLUDE"
  for dir in "${dirs[@]}"; do YOBU_CC_FLAGS+=" -isystem $dir"; done
  export YOBU_CC_FLAGS="$YOBU_CC_FLAGS -fno-exceptions -D_HAS_EXCEPTIONS=0 -ffunction-sections -fdata-sections -march=x86-64-v3"
  how=(-DCMAKE_TOOLCHAIN_FILE="$work/windows.cmake" -DNCNN_SIMPLESTL=ON -DNCNN_AVX=ON -DNCNN_AVX2=ON -DNCNN_FMA=ON -DNCNN_F16C=ON)
fi

[[ -z $for_mac ]] || how+=(-DCMAKE_OSX_DEPLOYMENT_TARGET=14.0)

cmake -S "$work/src" -B "$work/obj" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  "${how[@]}" "${flags[@]}" >"$work/configure.log" 2>&1 || { tail -n 40 "$work/configure.log" >&2; exit 1; }
cmake --build "$work/obj" --target ncnn --parallel "${YOBU_JOBS:-$(getconf _NPROCESSORS_ONLN)}" >"$work/build.log" 2>&1 || { tail -n 40 "$work/build.log" >&2; exit 1; }

if [[ $for_windows ]]; then
  cp "$(find "$work/obj/src" -maxdepth 1 -name '*ncnn*.lib' -o -maxdepth 1 -name libncnn.a | head -1)" "$lib/ncnn.lib"
elif [[ $for_mac ]]; then
  cp "$work/obj/src/libncnn.a" "$lib/"
else
  cp "$work/obj/src/libncnn.a" "$lib/"
  # The C++ runtime goes in statically too; renamed so the linker cannot pick the shared one.
  cp "$(g++ -print-file-name=libstdc++.a)" "$lib/libstdcxxs.a"
  cp "$(g++ -print-file-name=libgcc_eh.a)" "$lib/libgccehs.a"
fi
rm -rf "$work/src" "$work/obj"
touch "$stamp"
