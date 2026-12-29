# Third-party notices

Yobu's programs include the following components:

- **SQLCipher 4.14.0** (in `yobu`) - Copyright ZETETIC LLC, BSD style license.
  See `pkg/store/native/LICENSE.txt` (or `SQLCIPHER.txt` in the installed
  copy). It contains SQLite, which is in the public domain.
- **OpenSSL 3** (in the `yobu` of the release archives; other builds use the
  system's) - Copyright The OpenSSL Project Authors, licensed under Apache-2.0,
  the text in `docs/licenses/MAGIKA-APACHE-2.0.txt`.
- **ncnn 20261020** (in `yobu-lens`) - Copyright (C) 2017 Tencent, BSD
  3-Clause, with the third-party parts its licence file lists. See `pkg/lens/models/LICENSE-ncnn.txt` (or `NCNN.txt`
  in the installed copy). GCC's C++ runtime is linked with it under the GCC
  Runtime Library Exception.
- **The GNU C Library** (in `yobu-plug`, which is one static program; the others
  use the system's) - Copyright (C) Free Software Foundation, Inc.,
  LGPL-2.1-or-later, passed on here under Yobu's own GPL-3.0-or-later.
- **Magika's `standard_v3_3` model** - Copyright Google LLC and Magika
  contributors, licensed under Apache-2.0. See
  `docs/licenses/MAGIKA-APACHE-2.0.txt` (or the license file installed beside
  this notice).
- **PP-OCRv5 Mobile detection and Latin recognition models** - Copyright
  PaddlePaddle Authors, licensed under Apache-2.0. See
  `docs/licenses/PADDLEOCR-APACHE-2.0.txt`.
- **YOLOX-Nano COCO object detection model** - Copyright Megvii, Inc. and
  YOLOX contributors, licensed under Apache-2.0. See
  `docs/licenses/YOLOX-APACHE-2.0.txt`.
- **Blood 0.0.26** runtime, standard library and `image` and `svg` packages (in
  every program) - Copyright (c) 2026 Anomaly, licensed under MIT; the works they
  derive from are listed in `docs/licenses/BLOOD-THIRD-PARTY.md`. See `docs/licenses/BLOOD-MIT.txt`.
- **T3 Code's theme colours** (in `yobu` and `yobu-shelf`): how colours are worked
  out in OKLCH, the colours of the themes Ocean, Ember, Grove, Iris and T3 Chat,
  and which colours of a VS Code theme are used - Copyright (c) 2026 T3 Tools Inc.,
  licensed under MIT. See `docs/licenses/T3CODE-MIT.txt` (or the installed copy).
- **Simple Icons 15.12.0 language marks**, pinned to commit
  `b7fbdca71a1f9ac8b93f3128817ee82c5fef5d62` - licensed under CC0-1.0. See
  `docs/licenses/SIMPLE-ICONS-CC0-1.0.txt` (or the installed copy). Product
  names and logos remain the trademarks of their respective owners; inclusion
  does not imply endorsement.
- **Unicode 18.0 emoji and CLDR 49 names**, in `plugins/emoji/items.tsv` and, from
  Unicode alone, `pkg/base/built.blood` and the letters that look alike in
  `pkg/daemon/plug.blood` -
  Copyright (c) 1991-2026 Unicode, Inc., licensed under Unicode-3.0. See
  `docs/licenses/UNICODE-3.0.txt` (or the installed copy). `scripts/make-emoji.py`
  makes the list from checksum-pinned files of Unicode.

The models are converted from checksum-pinned upstream files and embedded in
`yobu-lens`; `pkg/lens/models/README.md` lists each change.

The PowerShell terminal glyph and the generic code fallback are Yobu-native
assets covered by Yobu's GPL-3.0-or-later license.
