#!/bin/sh
set -eu

PROJECT_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
CONFIG_HOME=${XDG_CONFIG_HOME:-"$HOME/.config"}
DATA_HOME=${XDG_DATA_HOME:-"$HOME/.local/share"}
BIN_HOME="$HOME/.local/bin"
QML_LINK="$CONFIG_HOME/quickshell/yobu"
CONFIG_FILE="$CONFIG_HOME/yobu/config.toml"
UNIT_DIR="$CONFIG_HOME/systemd/user"
DESKTOP_LINK="$DATA_HOME/applications/yobu.desktop"
ICON_LINK="$DATA_HOME/icons/hicolor/scalable/apps/yobu.svg"
LIVE_HYPR="$CONFIG_HOME/caelestia/hypr-user.lua"
TRACKED_HYPR="$HOME/code/proxmox/archer/configs/home/alperen/.config/caelestia/hypr-user.lua"
LIVE_VARS="$CONFIG_HOME/caelestia/hypr-vars.lua"
TRACKED_VARS="$HOME/code/proxmox/archer/configs/home/alperen/.config/caelestia/hypr-vars.lua"

for command in cargo curl quickshell qs systemctl wl-paste wl-copy hyprctl ydotool bwrap python3; do
    command -v "$command" >/dev/null 2>&1 || {
        printf 'Missing required command: %s\n' "$command" >&2
        exit 1
    }
done

link_owned_path() {
    source=$1
    target=$2
    mkdir -p "$(dirname "$target")"
    if [ -e "$target" ] && [ ! -L "$target" ]; then
        printf 'Refusing to replace non-symlink: %s\n' "$target" >&2
        exit 1
    fi
    ln -sfn "$source" "$target"
}

cargo build --manifest-path "$PROJECT_ROOT/Cargo.toml" --release --locked
link_owned_path "$PROJECT_ROOT/target/release/yobu" "$BIN_HOME/yobu"
link_owned_path "$PROJECT_ROOT/app" "$QML_LINK"
link_owned_path "$PROJECT_ROOT/systemd/yobu.service" "$UNIT_DIR/yobu.service"
link_owned_path "$PROJECT_ROOT/systemd/yobu-ui.service" "$UNIT_DIR/yobu-ui.service"
link_owned_path "$PROJECT_ROOT/assets/yobu.desktop" "$DESKTOP_LINK"
link_owned_path "$PROJECT_ROOT/assets/yobu.svg" "$ICON_LINK"

mkdir -p "$(dirname "$CONFIG_FILE")"
chmod 700 "$(dirname "$CONFIG_FILE")"
mkdir -p "$DATA_HOME/yobu" "${XDG_STATE_HOME:-$HOME/.local/state}/yobu"
chmod 700 "$DATA_HOME/yobu" "${XDG_STATE_HOME:-$HOME/.local/state}/yobu"
if [ ! -e "$CONFIG_FILE" ]; then
    install -m 600 "$PROJECT_ROOT/config.default.toml" "$CONFIG_FILE"
else
    printf 'Preserved existing %s\n' "$CONFIG_FILE"
fi

hypr_paths=$LIVE_HYPR
if [ -f "$TRACKED_HYPR" ]; then
    hypr_paths="$hypr_paths $TRACKED_HYPR"
fi
# Paths are controlled constants without whitespace on this workstation.
# shellcheck disable=SC2086
python3 "$PROJECT_ROOT/scripts/integrate-hyprland.py" install $hypr_paths
var_paths=$LIVE_VARS
if [ -f "$TRACKED_VARS" ]; then
    var_paths="$var_paths $TRACKED_VARS"
fi
# shellcheck disable=SC2086
python3 "$PROJECT_ROOT/scripts/integrate-hypr-vars.py" install $var_paths
python3 "$PROJECT_ROOT/scripts/disable-caelestia-clipboard.py" disable
pkill -f '^wl-paste --type (text|image) --watch cliphist store$' 2>/dev/null || true

systemctl --user daemon-reload
systemctl --user enable --now yobu.service yobu-ui.service
hyprctl reload >/dev/null

printf '\nYobu installed. Press Super+Shift+V to open Clipboard.\n'
printf 'Legacy cliphist data was preserved.\n'
