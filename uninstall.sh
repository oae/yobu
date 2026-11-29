#!/bin/sh
set -eu

PROJECT_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
CONFIG_HOME=${XDG_CONFIG_HOME:-"$HOME/.config"}
DATA_HOME=${XDG_DATA_HOME:-"$HOME/.local/share"}
LIVE_HYPR="$CONFIG_HOME/caelestia/hypr-user.lua"
TRACKED_HYPR="$HOME/code/homelab/archer/configs/home/alperen/.config/caelestia/hypr-user.lua"
LIVE_VARS="$CONFIG_HOME/caelestia/hypr-vars.lua"
TRACKED_VARS="$HOME/code/homelab/archer/configs/home/alperen/.config/caelestia/hypr-vars.lua"

systemctl --user disable --now yobu-ui.service yobu.service 2>/dev/null || true
hypr_paths=$LIVE_HYPR
if [ -f "$TRACKED_HYPR" ]; then
    hypr_paths="$hypr_paths $TRACKED_HYPR"
fi
# shellcheck disable=SC2086
python3 "$PROJECT_ROOT/scripts/integrate-hyprland.py" remove $hypr_paths
var_paths=$LIVE_VARS
if [ -f "$TRACKED_VARS" ]; then
    var_paths="$var_paths $TRACKED_VARS"
fi
# shellcheck disable=SC2086
python3 "$PROJECT_ROOT/scripts/integrate-hypr-vars.py" remove $var_paths
python3 "$PROJECT_ROOT/scripts/disable-caelestia-clipboard.py" enable

for path in \
    "$HOME/.local/bin/yobu" \
    "$CONFIG_HOME/quickshell/yobu" \
    "$CONFIG_HOME/systemd/user/yobu.service" \
    "$CONFIG_HOME/systemd/user/yobu-ui.service" \
    "$DATA_HOME/applications/yobu.desktop" \
    "$DATA_HOME/icons/hicolor/scalable/apps/yobu.svg"
do
    if [ -L "$path" ]; then
        rm "$path"
    fi
done

if [ "${1:-}" = "--purge" ]; then
    rm -f "$DATA_HOME/yobu/yobu.db" "$DATA_HOME/yobu/yobu.db-shm" "$DATA_HOME/yobu/yobu.db-wal"
    printf 'Removed the Yobu database. Remove its Secret Service item manually if desired.\n'
fi

systemctl --user daemon-reload
hyprctl reload >/dev/null 2>&1 || true
printf 'Yobu integration removed. Cliphist data was not touched.\n'
