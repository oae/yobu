#!/bin/sh
# Writes pkg/base/shipped.blood: which plugins come with Yobu, and the digest of each. `yobu` holds that list, and only
# `yobu` can make it, so there is another one for this in build/stage, which was built with the list as it was before.
# Run it before `blood check`: without the file nothing compiles. scripts/build.sh does it, too.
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

if [ ! -x "$stage" ] || [ -n "$(find pkg/base pkg/wire pkg/store pkg/daemon kit workspace.blood -newer "$stage" ! -path "$list" | head -n 1)" ]; then
    blood pkg fetch
    mkdir -p build/stage
    blood build yobu.daemon.main -o "$stage"
fi

set --
for plugin in assets/plugins/*/; do
    digest=$("$stage" plugin digest "$plugin")
    set -- "$@" "$(basename "$plugin")" "$digest"
done
write "$@"
