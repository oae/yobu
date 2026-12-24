#!/usr/bin/env bash
# Builds the reduced static ncnn that pkg/lens links: only the layers its three models use, fp32,
# one thread, no Vulkan. Output (git-ignored): pkg/lens/lib/{libncnn,libstdcxxs,libgccehs}.a
# Needs curl, cmake, ninja and g++. YOBU_JOBS limits the parallel jobs; YOBU_NCNN_DIR moves the work folder.
set -euo pipefail

VERSION=20261020
SHA256=699d9acc67489eee0993a551ca1ebc247bbf0f4e33babe1dec810e6a9a52b988
URL="https://github.com/Tencent/ncnn/releases/download/$VERSION/ncnn-$VERSION-full-source.zip"

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${YOBU_NCNN_DIR:-$root/build/ncnn}
lib="$root/pkg/lens/lib" # Blood links libraries only from inside the package
stamp="$lib/.built-$VERSION-$(sha256sum "${BASH_SOURCE[0]}" | cut -c1-16)-$(uname -m)"
[[ -e $stamp ]] && exit 0

mkdir -p "$work"
zip="$work/ncnn-$VERSION.zip"
if ! echo "$SHA256  $zip" | sha256sum --check --status 2>/dev/null; then
  curl --fail --silent --show-error --location --proto '=https' --output "$zip.part" "$URL"
  echo "$SHA256  $zip.part" | sha256sum --check --status || { echo "ncnn source has the wrong checksum" >&2; exit 1; }
  mv "$zip.part" "$zip"
fi
rm -rf "$work/src" "$work/obj" "$lib"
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

cmake -S "$work/src" -B "$work/obj" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_CXX_FLAGS="-ffunction-sections -fdata-sections" -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
  "${flags[@]}" >"$work/configure.log" 2>&1
cmake --build "$work/obj" --target ncnn --parallel "${YOBU_JOBS:-$(nproc)}" >"$work/build.log"

cp "$work/obj/src/libncnn.a" "$lib/"
# The C++ runtime goes in statically too; renamed so the linker cannot pick the shared one.
cp "$(g++ -print-file-name=libstdc++.a)" "$lib/libstdcxxs.a"
cp "$(g++ -print-file-name=libgcc_eh.a)" "$lib/libgccehs.a"
rm -rf "$work/src" "$work/obj"
touch "$stamp"
