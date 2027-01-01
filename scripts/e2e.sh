#!/usr/bin/env bash
# The five built programs together, cut off from this session: a private home, runtime folder, D-Bus, keyring,
# network and compositor, made-up clips, wl-clipboard as the other application and a script as the shelf.
#   scripts/build.sh && scripts/build-test-plugins.sh && scripts/e2e.sh        what has to work, about two minutes
#   scripts/e2e.sh measure                    memory, wake-ups and times with 1000 clips, with 160 applications and with 4000 clips, about two minutes
#   scripts/e2e.sh only threads               one part of the first, by the name of its file in scripts/e2e
# YOBU_BIN: folder with the programs, build/ by default. YOBU_OLD_DB and YOBU_OLD_KEY (hex): also open a copy of
# a history written by the older Rust program. Needs bubblewrap, dbus, gnome-keyring, libsecret, wl-clipboard,
# pango, python with gobject, curl, openssl, iproute2, diffutils, and a C compiler with wlroots.
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
root=$(dirname -- "$here")
bin=$(realpath -- "${YOBU_BIN:-$root/build}")
work="$root/build/e2e"
for tool in bwrap dbus-daemon gnome-keyring-daemon secret-tool wl-copy pango-view python3 curl openssl ip cc pkg-config diff; do
  command -v "$tool" >/dev/null || { echo "e2e.sh needs $tool" >&2; exit 1; }
done
/usr/bin/python3 -I -c 'import gi' 2>/dev/null || { echo "e2e.sh needs the python package gi (gobject)" >&2; exit 1; }
for program in yobu yobu-lens yobu-link yobu-plug; do
  [[ -x $bin/$program ]] || { echo "$bin/$program is missing: run scripts/build.sh" >&2; exit 1; }
done

# What comes with Yobu and nothing else: these get installed, and the hostile plugins of the tests are not far away.
if [[ ${1:-} != measure ]]; then
  ours() {
    local of
    [[ ! -L $bin/plugins ]] && diff -r --exclude=apps --exclude=t3-threads --exclude=text-tools "$root/assets/plugins" "$bin/plugins" || return 1
    for of in apps t3-threads text-tools; do cmp "$root/plugins/$of/plugin.json" "$bin/plugins/$of/plugin.json" && [[ $(ls "$bin/plugins/$of") =~ ^plugin.json$'\n'(x64|arm64).img$ ]] || return 1; done
  }
  ours || { echo "$bin/plugins is not what comes with Yobu: run scripts/build.sh" >&2; exit 1; }
  [[ -f $root/build/test-plugins/first/x64.img ]] || { echo "build/test-plugins is missing: run scripts/build-test-plugins.sh" >&2; exit 1; }
fi

mkdir -p "$work"
if [[ ! $work/compositor -nt $here/e2e/compositor.c ]]; then
  wlroots=$(pkg-config --list-package-names | grep '^wlroots-' | sort -V | tail -1)
  [[ -n $wlroots ]] || { echo "e2e.sh needs wlroots" >&2; exit 1; }
  # shellcheck disable=SC2046
  cc -DWLR_USE_UNSTABLE -o "$work/compositor" "$here/e2e/compositor.c" $(pkg-config --cflags --libs "$wlroots" wayland-server xkbcommon)
fi
if [[ ${1:-} != measure ]]; then
  # What Windows has on its clipboard is taken apart by code that needs nothing of Windows.
  c++ -std=c++20 -O1 -g -Wall -Wextra -fsanitize=address,undefined -fno-sanitize-recover=all -o "$work/dib" "$here/e2e/dib.cpp"
  "$work/dib"
  python3 -I "$here/e2e/jump.py"
fi
[[ $work/wall -nt $here/e2e/wall.c ]] || cc -O2 -Wall -Wextra -o "$work/wall" "$here/e2e/wall.c"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 -subj /CN=made-up \
  -addext 'subjectAltName=DNS:page.test,DNS:publish.x.com,DNS:api.fxtwitter.com,DNS:pbs.twimg.com,DNS:github.com,DNS:release-assets.githubusercontent.com' -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
printf '127.0.0.1 localhost\n93.184.216.34 page.test publish.x.com api.fxtwitter.com pbs.twimg.com github.com release-assets.githubusercontent.com\n' >"$work/hosts"
printf 'hosts: files\n' >"$work/nsswitch.conf"

old=()
[[ -z ${YOBU_OLD_DB:-} ]] || old=(--ro-bind "$(realpath -- "$YOBU_OLD_DB")" /tmp/old.db --setenv OLD_KEY "$YOBU_OLD_KEY")
# A network of its own, where page.test has a public address. The right to look at other programs is for `measure` and
# for the wall of yobu-plug.
network='ip link set lo up; ip address add 93.184.216.34/32 dev lo; echo 0 >/proc/sys/net/ipv4/ip_unprivileged_port_start; exec "$@"'
limit=240
[[ ${1:-} != measure ]] || limit=300
exec timeout -k 2 $limit unshare --map-root-user --net bash -euc "$network" - bwrap --die-with-parent --new-session \
  --unshare-user --unshare-pid --unshare-ipc --uid 1000 --gid 1000 --cap-add CAP_SYS_PTRACE --ro-bind / / --dev /dev --proc /proc --tmpfs /home --tmpfs /root --tmpfs /run --tmpfs /tmp --tmpfs /var/tmp \
  --ro-bind "$bin" /tmp/bin --ro-bind "$work" /tmp/work --ro-bind "$here/e2e" /tmp/e2e --ro-bind "$root" /tmp/repo --ro-bind-try "$root/build/test-plugins" /tmp/plugins \
  --ro-bind "$work/hosts" /etc/hosts --ro-bind "$work/nsswitch.conf" /etc/nsswitch.conf \
  --ro-bind "$work/cert.pem" "$(readlink -f /etc/ssl/certs/ca-certificates.crt)" \
  --dir /tmp/run --chmod 0700 /tmp/run --dir /tmp/home --size 8388608 --tmpfs /tmp/small --clearenv --setenv PATH /usr/bin --setenv LANG C.UTF-8 \
  --setenv HOME /tmp/home --setenv XDG_RUNTIME_DIR /tmp/run --setenv WAYLAND_DISPLAY w0 --setenv WLR_BACKENDS headless \
  --setenv DBUS_SESSION_BUS_ADDRESS unix:path=/tmp/run/bus "${old[@]}" --chdir /tmp \
  sh -c '[ $# -gt 1 ] || python3 -I /tmp/e2e/plug.py "$1" || exit 1; shift; exec python3 -I /tmp/e2e/e2e.py "$@"' - "$root" "$@"
