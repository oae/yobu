#!/bin/sh
# Puts the plugins that come with Yobu into build/plugins: the lists of assets/plugins as they are, and those of plugins/ built, with
# the image for this processor alone. Then it writes pkg/base/shipped.blood: which they are, and the digest of each. `yobu` holds that
# list, and only `yobu` can build plugins and make it, so there is another one for this in build/stage, which was built with the list as
# it was before. Run it before `blood check`: without the file nothing compiles. scripts/build.sh does it, too.
set -eu
cd "$(dirname "$0")/.."

export BLOOD_QUERY_V2_COLD=1 BLOOD_TOOLCHAIN_AUTO=0
command -v blood >/dev/null 2>&1 || PATH="$HOME/.blood/bin:$PATH"
list=pkg/base/shipped.blood
stage=build/stage/yobu
new=$(mktemp)
trap 'rm -f "$new"' EXIT

# The digests are the arguments: NAME DIGEST NAME DIGEST ...
write() {
    {
        printf '%s\n' '/// The plugins that come with Yobu: the folder of each in plugins/ beside the programs, and its digest (`digest_of`).' \
            '/// Written by scripts/build-plugins.sh.' 'namespace yobu.base' ''
        printf 'pub const SHIPPED: [(str, str); %s] = [\n' "$(($# / 2))"
        while [ $# -gt 0 ]; do
            printf '    ("%s", "%s")\n' "$1" "$2"
            shift 2
        done
        printf ']\n'
    } >"$new"
    # The time of a file that stays the same stays, too: nothing is built again because of it.
    cmp -s "$new" "$list" || cp "$new" "$list"
}
[ -e "$list" ] || write

if [ ! -x "$stage" ] || [ -n "$(find pkg/base pkg/wire pkg/store pkg/daemon pkg/plug kit plugins workspace.blood -newer "$stage" ! -path "$list" | head -n 1)" ]; then
    blood pkg fetch
    mkdir -p build/stage
    scripts/build-plug.sh
    cp build/yobu-plug build/stage/
    rm -rf build/stage/plugins
    blood build yobu.daemon.main -o "$stage"
fi

# An older build made a link of it.
rm -rf build/plugins
cp -r assets/plugins build/plugins
case $(uname -m) in aarch64) other=x64 ;; *) other=arm64 ;; esac
for plugin in plugins/*; do
    made=build/stage/$plugin
    if [ ! -d "$made" ]; then
        # Whoever stops it halfway gets it built again.
        rm -rf "$made.new"
        "$stage" plugin build "$plugin" --to "$made.new"
        rm "$made.new/$other.img"
        mv "$made.new" "$made"
    fi
    cp -r "$made" build/plugins/
done

# The lists first: in this order they get their places in a new history, and an older one has them already.
set --
for plugin in assets/plugins/* plugins/*; do
    digest=$("$stage" plugin digest "build/plugins/${plugin##*/}")
    set -- "$@" "${plugin##*/}" "$digest"
done
write "$@"
