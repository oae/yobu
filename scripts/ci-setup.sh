#!/usr/bin/env bash
# Prepares an Ubuntu 24.04 runner: build packages, and the pinned Blood toolchain checked against its SHA-256.
set -euo pipefail

VERSION=0.0.26
case $(uname -m) in
  x86_64)
    host=linux-x86_64
    sha256=48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6 ;;
  aarch64)
    host=linux-arm64
    sha256=5dfb7513c951b806aa32caf6c2bfedefd07e509571634624f5f27062ad219870 ;;
  *) echo "no Blood toolchain for $(uname -m)" >&2; exit 1 ;;
esac

sudo apt-get update -qq
sudo apt-get install -y -qq --no-install-recommends \
  clang-19 lld-19 cmake ninja-build g++ git curl ca-certificates \
  libssl-dev libcairo2-dev libpango1.0-dev libxkbcommon-dev bubblewrap dbus fonts-dejavu-core fonts-noto-color-emoji

archive="$RUNNER_TEMP/blood.tar.gz"
curl --fail --silent --show-error --location --proto '=https' --output "$archive" \
  "https://github.com/anomalyco/blood/releases/download/v$VERSION/blood-$VERSION-$host.tar.gz"
echo "$sha256  $archive" | sha256sum --check --quiet
mkdir -p "$RUNNER_TEMP/blood"
tar -xzf "$archive" -C "$RUNNER_TEMP/blood"

echo "$RUNNER_TEMP/blood" >>"$GITHUB_PATH"
printf '%s\n' BLOOD_CC=clang-19 BLOOD_TOOLCHAIN_AUTO=0 BLOOD_QUERY_V2_COLD=1 >>"$GITHUB_ENV"
