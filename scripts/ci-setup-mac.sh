#!/usr/bin/env bash
# Prepares one of GitHub's Macs: what builds ncnn, and the pinned Blood toolchain checked against its SHA-256.
set -euo pipefail

VERSION=0.0.26
sha256=d057a989731a975d68da322a5cee546b72dff5a0553ae9a7df0bf3cdbe2bf028

for tool in cmake ninja; do command -v "$tool" >/dev/null || brew install --quiet "$tool"; done
archive="$RUNNER_TEMP/blood.tar.gz"
curl --fail --silent --show-error --location --proto '=https' --output "$archive" \
  "https://github.com/anomalyco/blood/releases/download/v$VERSION/blood-$VERSION-macos-arm64.tar.gz"
echo "$sha256  $archive" | shasum --algorithm 256 --check --quiet
mkdir -p "$RUNNER_TEMP/blood"
tar -xzf "$archive" -C "$RUNNER_TEMP/blood"

echo "$RUNNER_TEMP/blood" >>"$GITHUB_PATH"
printf '%s\n' BLOOD_TOOLCHAIN_AUTO=0 BLOOD_QUERY_V2_COLD=1 MACOSX_DEPLOYMENT_TARGET=14.0 >>"$GITHUB_ENV"
