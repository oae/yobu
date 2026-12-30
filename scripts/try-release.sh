#!/usr/bin/env bash
# Runs in a fresh container of another distribution, as root, with the repository read-only at /src: unpacks the archive
# in dist/, installs it with its own installer, starts the programs, removes it again. On Arch also scripts/e2e.sh.
set -euo pipefail

archive="yobu-linux-$(uname -m)"
libraries=(python3 curl)
case $(. /etc/os-release; echo "$ID") in
  arch) pacman -Syu --noconfirm --needed "${libraries[@]/python3/python}" pango cairo libxkbcommon bubblewrap gcc pkgconf diffutils clang openssl dbus \
    gnome-keyring libsecret wl-clipboard iproute2 python-gobject ttf-dejavu && pacman -S --noconfirm --needed "$(pacman -Ssq '^wlroots' | sort -V | tail -1)" ;;
  debian) apt-get update -qq && apt-get install -y -qq --no-install-recommends "${libraries[@]}" libpangocairo-1.0-0 libxkbcommon0 ;;
  fedora) dnf install -y -q "${libraries[@]}" pango cairo libxkbcommon ;;
esac >/tmp/packages.log 2>&1 || { tail -20 /tmp/packages.log; exit 1; }

cp -r /src /tmp/src
cd /tmp/src/dist
sha256sum --check "$archive.tar.gz.sha256"
tar -xzf "$archive.tar.gz"
cd "$archive"

# No session here: what the installer tells systemd and Hyprland is only written down.
mkdir -p /tmp/stub /tmp/home
for name in systemctl hyprctl pkill; do
  printf '#!/bin/sh\necho "%s $*" >>/tmp/asked\n' "$name" >"/tmp/stub/$name"
  chmod +x "/tmp/stub/$name"
done
session=(env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME HOME=/tmp/home PATH="/tmp/stub:$PATH")
"${session[@]}" ./install.sh
grep -q 'systemctl --user restart yobu.service' /tmp/asked
/tmp/home/.local/bin/yobu --version
# Without Caelestia none of its files is made, and nobody's clipboard history is stopped.
grep -q 'yobu:toggle' /tmp/home/.config/yobu/hyprland.lua
[[ ! -e /tmp/home/.config/caelestia ]]
if grep -q cliphist /tmp/asked /tmp/home/.config/yobu/hyprland.lua; then echo "somebody's cliphist would be stopped"; exit 1; fi
[[ $(stat -c %a /tmp/home/.config/yobu/config.toml) == 600 ]]
# One that cannot end changes nothing, and tells nobody anything.
files() { find /tmp/home -type f -printf '%p %T@\n' | sort; }
before=$(files) said=$(wc -l </tmp/asked)
mv assets/yobu-tray.svg /tmp/
if "${session[@]}" ./install.sh; then echo "installed without all of its files"; exit 1; fi
mv /tmp/yobu-tray.svg assets/
[[ $(files) == "$before" && $(wc -l </tmp/asked) == "$said" ]]
# The settings of an older version are kept once for the way back to it.
kept=/tmp/home/.config/yobu/config.toml.before-plugins
[[ ! -e $kept ]]
for days in 7 8; do
  printf 'retention_days = %s\n' "$days" >/tmp/home/.config/yobu/config.toml
  "${session[@]}" ./install.sh
  [[ $(stat -c %a "$kept") == 600 && $(cat "$kept") == "retention_days = 7" ]]
done
mkdir /tmp/home/.config/caelestia
"${session[@]}" ./install.sh
grep -q 'yobu:toggle' /tmp/home/.config/caelestia/hypr-user.lua
"${session[@]}" /tmp/home/.local/bin/yobu ui-config >/dev/null
"${session[@]}" ./uninstall.sh
left=$(find /tmp/home -type f ! -name 'config.toml*' ! -name hypr-user.lua)
[[ -z $left ]] || { echo "left behind: $left"; exit 1; }

[[ $archive == *x86_64 && -e /etc/arch-release ]] || exit 0
# Not as root: nobody uses Yobu as root.
useradd --uid 1000 --create-home made-up
chown -R made-up: /tmp/src
cd /tmp/src
runuser -u made-up -- env YOBU_BIN="dist/$archive/build" scripts/e2e.sh
