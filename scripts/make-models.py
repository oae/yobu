#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["onnx==1.24.0", "numpy"]
# ///
"""Makes pkg/lens/models from the pinned upstream models: `uv run scripts/make-models.py`.

The results are committed, so nobody needs this to build. It downloads the same ONNX files as the
Rust app used, converts the three vision models with ncnn's pnnx (x86-64 Linux) in fp32, cuts
YOLOX's focus step (ncnn cannot run it; pkg/lens does it), and writes Magika's weights as one flat
f32 file with its first dense layer precomputed for each byte value.
"""
import hashlib, io, json, os, pathlib, subprocess, sys, tarfile, tempfile, urllib.request, zipfile

import numpy as np
import onnx
from onnx import numpy_helper

OUT = pathlib.Path(__file__).resolve().parent.parent / "pkg/lens/models"
HF = "https://huggingface.co/PaddlePaddle/"
DET = HF + "PP-OCRv5_mobile_det_onnx/resolve/e6f4fa85f00e168c862bc462aebca69eef9b3d3d/inference.onnx"
REC = HF + "latin_PP-OCRv5_mobile_rec_onnx/resolve/89d3a50e2c27e2e7cceeab0e944c25c807d5db4f/inference."
SOURCES = {
    "det.onnx": (DET, "a431985659dc921974177a95adcfbb90fd9e51989a5e04d70d0b75f597b6e61d"),
    "rec.onnx": (REC + "onnx", "7888113072263cb471b93f66dd5e2ad70548dc526fa1ace760d0d973dd121498"),
    "rec.yml": (REC + "yml", "0bbe984570f597af3638e50bdf2e8276f3ab26a61966096538b3b0d1849f5c84"),
    "yolox.onnx": ("https://github.com/Megvii-BaseDetection/YOLOX/releases/download/0.1.1rc0/yolox_nano.onnx",
                   "c789161ed43c8269fcd4e67c67eeeb4e80c622da2eb296a20bc6007bd18a0b7d"),
    "magika.crate": ("https://static.crates.io/crates/magika/magika-1.1.0.crate",
                     "3aee5ecdbd182547ca3dfcd74c5bcd7f8c57384ad03cb79ef6e3bdf8d56abcdf"),
    "pnnx.zip": ("https://github.com/pnnx/pnnx/releases/download/20261020/pnnx-20261020-linux.zip",
                 "6cfff631178e02e62542e72bf14e0045dfce62095bbc1f633176e9c0778ab8a6"),
}
SHAPES = {
    "det": ["inputshape=[1,3,544,960]f32", "inputshape2=[1,3,960,640]f32"],
    "rec": ["inputshape=[1,3,48,320]f32", "inputshape2=[1,3,48,800]f32"],
    "yolox": ["inputshape=[1,3,416,416]f32"],
}


def fetch(name):
    url, digest = SOURCES[name]
    data = urllib.request.urlopen(url, timeout=120).read()
    if hashlib.sha256(data).hexdigest() != digest:
        sys.exit(f"{name}: wrong checksum")
    return data


def without_focus(param):
    """Drops YOLOX's slice and concat nodes: the input is then 12x208x208 instead of 3x416x416."""
    lines = param.splitlines()
    end = next(i for i, l in enumerate(lines) if l.startswith("Concat"))
    first = lines[end + 1].split()
    first[4] = "in0"
    layers, blobs = map(int, lines[1].split())
    head = [lines[0], f"{layers - (end - 2)} {blobs - 9}", "Input in0 0 1 in0", " ".join(first)]
    return "\n".join(head + lines[end + 2:]) + "\n"


def characters(yml):
    """The recogniser's classes 1.., one per line. Its last class, a space, is added by the reader."""
    listed = yml.split("character_dict:\n", 1)[1].splitlines()
    out = []
    for line in listed:
        if not line.startswith("  - "):
            continue
        v = line[4:].strip()
        if len(v) >= 2 and v[0] == v[-1] == "'":
            v = v[1:-1].replace("''", "'")
        elif len(v) >= 2 and v[0] == v[-1] == '"':
            v = json.loads(v)
        out.append(v)
    return "".join(c + "\n" for c in out)


def magika(crate):
    raw = tarfile.open(fileobj=io.BytesIO(crate)).extractfile("magika-1.1.0/src/model.onnx").read()
    tensors = {t.name: numpy_helper.to_array(t) for t in onnx.load_from_string(raw).graph.initializer}

    def find(suffix, shape):
        found = [v for k, v in tensors.items() if k.endswith(suffix) and list(v.shape) == shape]
        assert len(found) == 1, (suffix, shape)
        return found[0].astype("<f4")

    f = np.float32
    x = find("Const:0", [257, 64]) + find("Dense_0/Reshape:0", [1, 1, 64])[0, 0]
    gelu = x * (0.5 * (1 + np.tanh(f(0.7978845834732056) * (x + x * (x * (f(0.044714998453855515) * x))))))
    conv = find("transpose_3:0", [512, 256, 5, 1])[..., 0].transpose(2, 1, 0).reshape(1280, 512)
    parts = [np.stack([conv[:, i * 16:i * 16 + 16] for i in range(32)]), gelu,
             find("LayerNorm_0/Reshape_2:0", [1, 512, 1]), find("LayerNorm_0/Reshape_3:0", [1, 512, 1]),
             find("const_fold_opt__209", [1, 512, 1]),
             find("LayerNorm_1/Reshape_2:0", [1, 512]), find("LayerNorm_1/Reshape_3:0", [1, 512]),
             find("Const_24:0", [512, 214]), find("Dense_1/Reshape:0", [1, 214])]
    return np.concatenate([p.ravel() for p in parts]).astype("<f4").tobytes()


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        zipfile.ZipFile(io.BytesIO(fetch("pnnx.zip"))).extractall(tmp)
        pnnx = next(tmp.glob("*/pnnx"))
        pnnx.chmod(0o755)
        for name, shapes in SHAPES.items():
            (tmp / f"{name}.onnx").write_bytes(fetch(f"{name}.onnx"))
            subprocess.run([pnnx, f"{name}.onnx", *shapes, "fp16=0"], cwd=tmp, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            param = (tmp / f"{name}.ncnn.param").read_text()
            (OUT / f"{name}.param").write_text(without_focus(param) if name == "yolox" else param)
            (OUT / f"{name}.bin").write_bytes((tmp / f"{name}.ncnn.bin").read_bytes())
    (OUT / "latin.txt").write_text(characters(fetch("rec.yml").decode()), encoding="utf-8")
    (OUT / "magika.bin").write_bytes(magika(fetch("magika.crate")))
    done = subprocess.run(["sha256sum", "--check", "--quiet", "SHA256SUMS"], cwd=OUT)
    sys.exit(done.returncode)


main()
