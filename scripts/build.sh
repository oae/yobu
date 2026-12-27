#!/bin/sh
# Builds Yobu's five programs into build/. The first run downloads and builds ncnn as well.
set -eu
cd "$(dirname "$0")/.."

export BLOOD_QUERY_V2_COLD=1 BLOOD_TOOLCHAIN_AUTO=0
version=$(sed -n 's/.*toolchain: "\([0-9.]*\)".*/\1/p' workspace.blood)
command -v blood >/dev/null 2>&1 || PATH="$HOME/.blood/bin:$PATH"
case "$(blood --version 2>/dev/null || true)" in
    "blood $version "*) ;;
    *)
        cat >&2 <<END
Yobu is written in Blood and needs exactly version $version. To get it:
  curl -fsSLO https://raw.githubusercontent.com/anomalyco/blood/v$version/tools/install/install.sh
  sh install.sh --version $version
END
        exit 1
        ;;
esac

scripts/build-ncnn.sh
blood pkg fetch
scripts/build-plugins.sh
blood build yobu.daemon.main --opt s --lto full -o build/yobu
blood build yobu.shelf.main -o build/yobu-shelf
blood build yobu.lens.main -o build/yobu-lens
blood build yobu.link.main --opt s --lto full -o build/yobu-link
scripts/build-plug.sh

# Yobu's own plugins, beside the programs as they are installed. An older build made a link of it.
rm -rf build/plugins
cp -r assets/plugins build/plugins
