# Embedded vision models

These runtime artifacts are compiled into `yobu`; installers and release
archives must not publish them as sidecar files.

| File | Upstream revision/release | SHA-256 |
| --- | --- | --- |
| `ppocrv5-mobile-det.onnx` | `PaddlePaddle/PP-OCRv5_mobile_det_onnx@e6f4fa85f00e168c862bc462aebca69eef9b3d3d` | `a431985659dc921974177a95adcfbb90fd9e51989a5e04d70d0b75f597b6e61d` |
| `ppocrv5-mobile-det.yml` | same | `98069072e1b6b37d727fd9d9f11725faa46d6ea0de012f2ed26caea011c37699` |
| `ppocrv5-latin-mobile-rec.onnx` | `PaddlePaddle/latin_PP-OCRv5_mobile_rec_onnx@89d3a50e2c27e2e7cceeab0e944c25c807d5db4f` | `7888113072263cb471b93f66dd5e2ad70548dc526fa1ace760d0d973dd121498` |
| `ppocrv5-latin-mobile-rec.yml` | same | `0bbe984570f597af3638e50bdf2e8276f3ab26a61966096538b3b0d1849f5c84` |
| `yolox-nano.onnx` | `YOLOX 0.1.1rc0` | `c789161ed43c8269fcd4e67c67eeeb4e80c622da2eb296a20bc6007bd18a0b7d` |

PaddleOCR and YOLOX are licensed under Apache-2.0. See
`docs/licenses/PADDLEOCR-APACHE-2.0.txt` and
`docs/licenses/YOLOX-APACHE-2.0.txt`.
