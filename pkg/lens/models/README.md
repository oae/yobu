# Models inside `yobu-lens`

`models.c` embeds these files, so nothing here is installed on its own. `scripts/make-models.py`
makes them again from the pinned upstream files and checks `SHA256SUMS`; the conversion is
byte-for-byte repeatable.

| Files | Made from | Changes |
| --- | --- | --- |
| `det.*` | `PaddlePaddle/PP-OCRv5_mobile_det_onnx@e6f4fa85` | pnnx 20261020, `fp16=0` |
| `rec.*` | `PaddlePaddle/latin_PP-OCRv5_mobile_rec_onnx@89d3a50e` | pnnx 20261020, `fp16=0` |
| `latin.txt` | the same repository's `inference.yml` | its `character_dict`, one per line |
| `yolox.*` | YOLOX 0.1.1rc0 `yolox_nano.onnx` | pnnx 20261020, `fp16=0`, focus slices removed |
| `magika.bin` | `standard_v3_3` in the `magika` 1.1.0 crate | weights as flat f32, first layer precomputed per byte |

fp32 on purpose: fp16 weights lost and invented objects and changed text.

PaddleOCR (PaddlePaddle Authors), YOLOX (Megvii, Inc. and contributors) and Magika (Google LLC) are
under Apache-2.0: `LICENSE-APACHE-2.0.txt`. `scripts/build-ncnn.sh` links ncnn 20261020 (Tencent,
BSD 3-Clause): `LICENSE-ncnn.txt`.
