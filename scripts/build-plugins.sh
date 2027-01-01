#!/bin/sh
# Puts the plugins that come with Yobu into build/plugins: the lists of assets/plugins as they are, and those of plugins/ built, with
# the image for this processor alone. Then it writes pkg/base/shipped.blood: which they are, and the digest of each. `yobu` holds that
# list, and only `yobu` can build plugins and make it, so there is another one for this in build/stage, which was built with the list as
# it was before. Run it before `blood check`: without the file nothing compiles. scripts/build.sh does it, too.
# `build-plugins.sh mac` makes them for a Mac with Apple's chip instead, in build/mac/plugins, and the list in build/mac/shipped.blood.
# scripts/build-mac.sh takes them from there.
# The same file says which build this is, for the page About of the settings, `yobu --version` and the look for a newer one. With
# YOBU_TRACK=nightly it is called a nightly build.
set -eu
cd "$(dirname "$0")/.."

export BLOOD_QUERY_V2_COLD=1 BLOOD_TOOLCHAIN_AUTO=0
command -v blood >/dev/null 2>&1 || PATH="$HOME/.blood/bin:$PATH"
list=pkg/base/shipped.blood out=build/plugins
stage=build/stage/yobu
new=$(mktemp)
trap 'rm -f "$new"' EXIT

# The commit and its day. A + behind it: something has changed since. Without a checkout both are empty, and nobody is told.
build='' built='' time=0
case ${YOBU_TRACK:=stable} in stable | nightly) ;; *) echo "YOBU_TRACK is stable or nightly" >&2; exit 1 ;; esac
if [ -e .git ]; then
    here() { git -c safe.directory="$PWD" "$@" 2>/dev/null; }
    build=$(here rev-parse --short=8 HEAD || true)
    built=$(LC_ALL=C here show -s --format=%cd --date=format:'%-d %B %Y' HEAD || true)
    time=$(here show -s --format=%ct HEAD || echo 0)
    [ -z "$build" ] || [ -z "$(here status --porcelain --untracked-files=no)" ] || build=$build+
fi

# The digests are the arguments behind the file: NAME DIGEST NAME DIGEST ...
write() {
    to=$1
    shift
    {
        printf '%s\n' '/// The plugins that come with Yobu: the folder of each in plugins/ beside the programs, and its digest (`digest_of`).' \
            '/// Written by scripts/build-plugins.sh.' 'namespace yobu.base' ''
        printf 'pub const SHIPPED: [(str, str); %s] = [\n' "$(($# / 2))"
        while [ $# -gt 0 ]; do
            printf '    ("%s", "%s")\n' "$1" "$2"
            shift 2
        done
        printf ']\n'
        printf '%s\n' '/// The commit that this Yobu was built from, and its day. Empty when it was built without a checkout.'
        printf 'pub const BUILD: str = "%s"\npub const BUILD_DAY: str = "%s"\n' "$build" "$built"
        printf '%s\n' '/// When that commit was made, in seconds since 1970, or 0, and which releases it belongs to.'
        printf 'pub const BUILD_TIME: i64 = %s\npub const TRACK: str = "%s"\n' "$time" "$YOBU_TRACK"
    } >"$new"
    # The time of a file that stays the same stays, too: nothing is built again because of it.
    cmp -s "$new" "$to" || cp "$new" "$to"
}
# One of an older checkout has no number or no track yet.
grep -q "^pub const TRACK" "$list" 2>/dev/null || write "$list"

if [ ! -x "$stage" ] || [ -n "$(find pkg/base pkg/wire pkg/store pkg/daemon pkg/plug kit plugins workspace.blood -newer "$stage" ! -path "$list" | head -n 1)" ]; then
    blood pkg fetch
    mkdir -p build/stage
    scripts/build-plug.sh
    cp build/yobu-plug build/stage/
    rm -rf build/stage/plugins
    blood build yobu.daemon.main -o "$stage"
fi

if [ "${1-}" = mac ]; then
    list=build/mac/shipped.blood out=build/mac/plugins
    mkdir -p build/mac
fi
# An older build made a link of it.
rm -rf "$out"
cp -r assets/plugins "$out"
case ${1-}$(uname -m) in mac* | aarch64) cpu=arm64 other=x64 ;; *) cpu=x64 other=arm64 ;; esac
for plugin in plugins/*; do
    made=build/stage/$plugin
    # An older build left one image away.
    if [ ! -e "$made/$cpu.img" ] || [ ! -e "$made/$other.img" ]; then
        # Whoever stops it halfway gets it built again.
        rm -rf "$made.new" "$made"
        "$stage" plugin build "$plugin" --to "$made.new"
        mv "$made.new" "$made"
    fi
    cp -r "$made" "$out/"
    rm "$out/${plugin##*/}/$other.img"
done

# The lists first: in this order they get their places in a new history, and an older one has them already.
set --
for plugin in assets/plugins/* plugins/*; do
    digest=$("$stage" plugin digest "$out/${plugin##*/}")
    set -- "$@" "${plugin##*/}" "$digest"
done
write "$list" "$@"
