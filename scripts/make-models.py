#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["onnx==1.24.0", "numpy"]
# ///
"""Makes pkg/lens/models from the pinned upstream models: `uv run scripts/make-models.py`.

The results are committed, so nobody needs this to build. It downloads the same ONNX files as the
Rust app used, converts the three vision models with ncnn's pnnx (x86-64 Linux) in fp32, cuts
YOLOX's focus step (ncnn cannot run it; pkg/lens does it), folds single numbers into the weights beside
them, and writes Magika's weights as one array with its first dense layer precomputed for each byte value.
The weights are stored in 16 bits.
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


def folded(param, weights):
    """The same net with each single multiplication, addition and HardSwish inside the convolution beside it.

    PaddleOCR trains one number to multiply with and one to add around every activation: 250 steps over
    the whole picture that the weights can do. A padded convolution then pads with what those numbers
    would turn into zero. The weights come back as the arrays ncnn reads, each with its mark."""
    head, _, *lines = param.splitlines()
    layers, at = [], 0
    for line in lines:
        kind, name, i, o, *rest = line.split()
        i, o = int(i), int(o)
        arg = dict(a.split("=", 1) for a in rest[i + o:])
        x = {"kind": kind, "name": name, "in": rest[:i], "out": rest[i:i + o], "arg": arg, "data": []}
        n = lambda k: int(arg.get(k, 0))
        sizes = []  # what ncnn marks with four zeros in front, and what it does not
        match kind:
            case "Convolution" | "ConvolutionDepthWise" | "Deconvolution":
                sizes = [(n("6"), 1)] + [(n("0"), 0)] * n("5")
            case "InnerProduct":
                sizes = [(n("2"), 1)] + [(n("0"), 0)] * n("1")
            case "Gemm":
                sizes = [(n("8") * n("9"), 1), (n("8"), 1)]
            case "MultiHeadAttention":
                sizes = [(n("2"), 1), (n("0"), 0)] * 4
            case "LayerNorm":
                sizes = [(n("0"), 0)] * 2
        for count, marked in sizes:
            assert not marked or weights[at:at + 4] == bytes(4)
            x["data"].append((marked, np.frombuffer(weights, "<f4", count, at + 4 * marked).astype("f8")))
            at += 4 * marked + 4 * count
        layers.append(x)
    assert at == len(weights)

    def users(blob):
        return [x for x in layers if blob in x["in"]]

    def number(x):
        return x["kind"] == "BinaryOp" and x["arg"].get("1") == "1" and x["arg"]["0"] in "02"

    def drop(x):
        for u in users(x["out"][0]):
            u["in"] = [x["in"][0] if b == x["out"][0] else b for b in u["in"]]
        layers.remove(x)

    for x in list(layers):
        if x["kind"] not in ("Convolution", "ConvolutionDepthWise") or len(x["data"]) < 2:
            continue
        w, b = x["data"][0][1], x["data"][1][1]
        while len(after := users(x["out"][0])) == 1 and number(after[0]):
            v = float(after[0]["arg"]["2"])
            if after[0]["arg"]["0"] == "2":
                w *= v
                b *= v
            else:
                b += v
            drop(after[0])
        if len(after) == 1 and after[0]["kind"] == "HardSwish":
            x["arg"] |= {"9": "6", "-23310": f'2,{after[0]["arg"]["0"]},{after[0]["arg"]["1"]}'}
            drop(after[0])
        # Its input is scale * y + shift.
        scale, shift, y, before = 1.0, 0.0, x["in"][0], []
        while (p := next(p for p in layers if y in p["out"])) and number(p) and len(users(y)) == 1:
            v = float(p["arg"]["2"])
            scale, shift = (scale * v, shift) if p["arg"]["0"] == "2" else (scale, shift + scale * v)
            y = p["in"][0]
            before.append(p)
        b += shift * w.reshape(len(b), -1).sum(1)
        w *= scale
        if shift and int(x["arg"]["4"]):
            x["arg"]["18"] = repr(float(np.float32(-shift / scale)))
        for p in before:
            drop(p)
    text = [head, f'{len(layers)} {sum(len(x["out"]) for x in layers)}']
    for x in layers:
        if x["kind"] == "Convolution" and x["arg"]["11"] == "3" and x["arg"]["3"] == "1":
            x["arg"]["31"] = "96"  # no Winograd and no sgemm for these six: 10 ms slower for a whole picture, 55 MB less
        numbers = (f"{k}={v}" for k, v in x["arg"].items())
        text.append(" ".join([x["kind"], x["name"], str(len(x["in"])), str(len(x["out"])), *x["in"], *x["out"], *numbers]))
    return "\n".join(text) + "\n", [a for x in layers for a in x["data"]]


def packed(values):
    """Weights as models.c reads them: 256 and more as 16 bit steps, with their f32 size before every 32."""
    v = np.ravel(values).astype("<f4")
    if len(v) < 256:
        return v.tobytes()
    v = np.pad(v, (0, -len(v) % 32)).reshape(-1, 32)
    out = np.empty(len(v), [("step", "<f4"), ("v", "<i2", 32)])
    out["step"] = abs(v).max(1) / np.float32(32767)
    out["v"] = np.round(v / np.where(out["step"] > 0, out["step"], np.float32(1))[:, None])
    return out.tobytes()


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
    return packed(np.concatenate([p.ravel() for p in parts]))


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
            param, weights = folded(without_focus(param) if name == "yolox" else param, (tmp / f"{name}.ncnn.bin").read_bytes())
            (OUT / f"{name}.param").write_text(param)
            (OUT / f"{name}.bin").write_bytes(b"".join(bytes(4 * m) + packed(d) for m, d in weights))
    (OUT / "latin.txt").write_text(characters(fetch("rec.yml").decode()), encoding="utf-8")
    (OUT / "magika.bin").write_bytes(magika(fetch("magika.crate")))
    done = subprocess.run(["sha256sum", "--check", "--quiet", "SHA256SUMS"], cwd=OUT)
    sys.exit(done.returncode)


main()
