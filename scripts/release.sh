#!/usr/bin/env bash
# Packs the programs in build/ with everything install.sh needs: dist/yobu-linux-<machine>.tar.gz and its SHA-256.
#   scripts/release.sh [TAG]      with a tag it has to be the version the programs were built with
# The archive has the layout of the repository without its sources, so the same install.sh and uninstall.sh work in both.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# "yobu 0.2.0 (88c0c997, 31 December 2026)"
version=$(build/yobu --version | cut -d " " -f 1,2)
[[ -z ${1:-} || $1 == "v${version#yobu }" ]] || { echo "the tag is $1, the programs say '$version'" >&2; exit 1; }

name="yobu-linux-$(uname -m)"
out="dist/$name"
rm -rf "${out:?}"
mkdir -p "$out"/{build,scripts,docs/licenses}
cp -r build/yobu build/yobu-shelf build/yobu-lens build/yobu-link build/yobu-plug build/plugins "$out/build/"
cp scripts/integrate-hyprland.py scripts/integrate-hypr-vars.py scripts/disable-caelestia-clipboard.py "$out/scripts/"
cp -r assets systemd config.default.toml install.sh uninstall.sh LICENSE README.md THIRD_PARTY_NOTICES.md "$out/"
rm -r "$out/assets/plugins" # they are in build/
cp docs/*.md docs/theme.schema.json "$out/docs/"
cp docs/licenses/* "$out/docs/licenses/"
cp pkg/store/native/LICENSE.txt "$out/docs/licenses/SQLCIPHER.txt"
cp pkg/lens/models/LICENSE-ncnn.txt "$out/docs/licenses/NCNN.txt"

# The same input gives the same archive.
tar -C dist --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$(git log -1 --format=%ct)" -cf - "$name" | gzip -n9 >"$out.tar.gz"
(cd dist && sha256sum "$name.tar.gz" >"$name.tar.gz.sha256")
echo "$version: $out.tar.gz"
