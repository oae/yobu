#!/usr/bin/env bash
set -euo pipefail

project_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
destination="$project_root/src/models"
temporary=$(mktemp -d)
trap 'rm -rf -- "$temporary"' EXIT

download() {
  local url=$1
  local output=$2
  curl --fail --location --proto '=https' --tlsv1.2 --retry 3 \
    --output "$temporary/$output" "$url"
}

download "https://huggingface.co/PaddlePaddle/PP-OCRv5_mobile_det_onnx/resolve/e6f4fa85f00e168c862bc462aebca69eef9b3d3d/inference.onnx" "ppocrv5-mobile-det.onnx"
download "https://huggingface.co/PaddlePaddle/PP-OCRv5_mobile_det_onnx/resolve/e6f4fa85f00e168c862bc462aebca69eef9b3d3d/inference.yml" "ppocrv5-mobile-det.yml"
download "https://huggingface.co/PaddlePaddle/latin_PP-OCRv5_mobile_rec_onnx/resolve/89d3a50e2c27e2e7cceeab0e944c25c807d5db4f/inference.onnx" "ppocrv5-latin-mobile-rec.onnx"
download "https://huggingface.co/PaddlePaddle/latin_PP-OCRv5_mobile_rec_onnx/resolve/89d3a50e2c27e2e7cceeab0e944c25c807d5db4f/inference.yml" "ppocrv5-latin-mobile-rec.yml"
download "https://github.com/Megvii-BaseDetection/YOLOX/releases/download/0.1.1rc0/yolox_nano.onnx" "yolox-nano.onnx"

cd -- "$temporary"
sha256sum --check <<'EOF'
a431985659dc921974177a95adcfbb90fd9e51989a5e04d70d0b75f597b6e61d  ppocrv5-mobile-det.onnx
98069072e1b6b37d727fd9d9f11725faa46d6ea0de012f2ed26caea011c37699  ppocrv5-mobile-det.yml
7888113072263cb471b93f66dd5e2ad70548dc526fa1ace760d0d973dd121498  ppocrv5-latin-mobile-rec.onnx
0bbe984570f597af3638e50bdf2e8276f3ab26a61966096538b3b0d1849f5c84  ppocrv5-latin-mobile-rec.yml
c789161ed43c8269fcd4e67c67eeeb4e80c622da2eb296a20bc6007bd18a0b7d  yolox-nano.onnx
EOF

install -d -m 0755 -- "$destination"
install -m 0644 -- ./*.onnx ./*.yml "$destination/"
