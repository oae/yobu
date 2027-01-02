#!/bin/sh
# Removes what install.sh put in place. Settings and the database key always stay; the database goes only with --purge.
set -eu

PROJECT_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
CONFIG_HOME=${XDG_CONFIG_HOME:-"$HOME/.config"}
DATA_HOME=${XDG_DATA_HOME:-"$HOME/.local/share"}
CACHE_HOME=${XDG_CACHE_HOME:-"$HOME/.cache"}
LIB_HOME="$HOME/.local/lib/yobu"
LIVE_HYPR="$CONFIG_HOME/caelestia/hypr-user.lua"
TRACKED_HYPR="$HOME/code/homelab/archer/configs/home/alperen/.config/caelestia/hypr-user.lua"
LIVE_VARS="$CONFIG_HOME/caelestia/hypr-vars.lua"
TRACKED_VARS="$HOME/code/homelab/archer/configs/home/alperen/.config/caelestia/hypr-vars.lua"

# yobu-ui.service is from an older version. The shelf leaves with the daemon.
systemctl --user disable --now yobu-ui.service yobu.service 2>/dev/null || true

for script in integrate-hyprland:"$LIVE_HYPR" integrate-hyprland:"$TRACKED_HYPR" integrate-hypr-vars:"$LIVE_VARS" integrate-hypr-vars:"$TRACKED_VARS"; do
    [ ! -f "${script#*:}" ] || python3 "$PROJECT_ROOT/scripts/${script%%:*}.py" remove "${script#*:}"
done
python3 "$PROJECT_ROOT/scripts/disable-caelestia-clipboard.py" enable

rm -f "$HOME/.local/bin/yobu" "$LIB_HOME/yobu-shelf" "$LIB_HOME/yobu-lens" "$LIB_HOME/yobu-link" "$LIB_HOME/yobu-plug" \
    "$CONFIG_HOME/systemd/user/yobu.service" "$CONFIG_HOME/systemd/user/yobu-ui.service" \
    "$CONFIG_HOME/systemd/user/yobu-mend.service" "$CONFIG_HOME/systemd/user/graphical-session.target.wants/yobu-mend.service" \
    "$DATA_HOME/applications/yobu.desktop" "$DATA_HOME/icons/hicolor/scalable/apps/yobu.svg" \
    "$DATA_HOME/icons/hicolor/scalable/apps/yobu-tray.svg" "$CACHE_HOME/yobu/fonts" "$CONFIG_HOME/yobu/hyprland.lua"
# Only the plugins that come with Yobu are here, and there what an update had fetched.
rm -rf "$LIB_HOME/plugins" "${XDG_STATE_HOME:-"$HOME/.local/state"}/yobu/update"
[ ! -d "$LIB_HOME" ] || rmdir --ignore-fail-on-non-empty "$LIB_HOME"
[ ! -L "$CONFIG_HOME/quickshell/yobu" ] || rm "$CONFIG_HOME/quickshell/yobu"

if [ "${1:-}" = "--purge" ]; then
    for name in yobu.db yobu.db-new yobu.db-damaged; do
        rm -f "$DATA_HOME/yobu/$name" "$DATA_HOME/yobu/$name-shm" "$DATA_HOME/yobu/$name-wal"
    done
    # Yobu's own copies of plugins that were allowed, each in a folder called after its digest. What is in
    # ~/.config/yobu/plugins is yours and stays.
    for copy in "$DATA_HOME"/yobu/plugins/*; do
        name=${copy##*/}
        name=${name%.new}
        case $name in *[!0-9a-f]*) continue ;; esac
        [ "${#name}" -ne 64 ] || [ -L "$copy" ] || rm -rf -- "$copy"
    done
    printf 'Removed the Yobu database. Remove its Secret Service item manually if desired.\n'
fi

systemctl --user daemon-reload
hyprctl reload >/dev/null 2>&1 || true
printf 'Yobu is removed. If you added a line for it to your Hyprland config, take that out too.\n'
