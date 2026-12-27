#!/bin/sh
# Installs Yobu for this user, and builds it first unless this is a release archive, which has the programs in it.
# Safe to run again, and it replaces the older Rust and Quickshell version. Settings, history and the database key
# are never touched.
set -eu

PROJECT_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
CONFIG_HOME=${XDG_CONFIG_HOME:-"$HOME/.config"}
DATA_HOME=${XDG_DATA_HOME:-"$HOME/.local/share"}
STATE_HOME=${XDG_STATE_HOME:-"$HOME/.local/state"}
LIB_HOME="$HOME/.local/lib/yobu"
UNIT_DIR="$CONFIG_HOME/systemd/user"
CONFIG_FILE="$CONFIG_HOME/yobu/config.toml"
LIVE_HYPR="$CONFIG_HOME/caelestia/hypr-user.lua"
TRACKED_HYPR="$HOME/code/homelab/archer/configs/home/alperen/.config/caelestia/hypr-user.lua"
LIVE_VARS="$CONFIG_HOME/caelestia/hypr-vars.lua"
TRACKED_VARS="$HOME/code/homelab/archer/configs/home/alperen/.config/caelestia/hypr-vars.lua"

# A release archive has no sources.
[ -d "$PROJECT_ROOT/pkg" ] && tools="git clang cmake ninja g++" || tools=
for command in $tools curl systemctl hyprctl bwrap python3; do
    command -v "$command" >/dev/null 2>&1 || {
        printf 'Missing required command: %s\n' "$command" >&2
        exit 1
    }
done

[ -z "$tools" ] || "$PROJECT_ROOT/scripts/build.sh"

# Nothing is replaced by programs that cannot start here.
missing=$(ldd "$PROJECT_ROOT"/build/yobu "$PROJECT_ROOT"/build/yobu-shelf "$PROJECT_ROOT"/build/yobu-lens "$PROJECT_ROOT"/build/yobu-link 2>&1 | grep 'not found' | sort -u || true)
if [ -n "$missing" ] || ! "$PROJECT_ROOT/build/yobu" --version >/dev/null; then
    printf 'These programs cannot run on this machine.\n%s\n' "$missing" >&2
    exit 1
fi

# put MODE SOURCE TARGET: a rename, so nobody ever sees half a file and an old symlink is replaced, not followed.
put() {
    mkdir -p "$(dirname "$3")"
    install -m "$1" "$PROJECT_ROOT/$2" "$3.new"
    mv -fT "$3.new" "$3"
}

# The older version enabled its Quickshell unit at login; the shelf is now started by the daemon.
systemctl --user disable --now yobu-ui.service 2>/dev/null || true
if [ -L "$CONFIG_HOME/quickshell/yobu" ]; then
    rm "$CONFIG_HOME/quickshell/yobu"
elif [ -e "$CONFIG_HOME/quickshell/yobu" ]; then
    printf 'Left alone, no longer used: %s\n' "$CONFIG_HOME/quickshell/yobu"
fi

put 755 build/yobu-shelf "$LIB_HOME/yobu-shelf"
put 755 build/yobu-lens "$LIB_HOME/yobu-lens"
put 755 build/yobu-link "$LIB_HOME/yobu-link"
put 755 build/yobu-plug "$LIB_HOME/yobu-plug"
for file in "$PROJECT_ROOT"/build/plugins/*/*; do
    file=${file#"$PROJECT_ROOT/build/"}
    put 644 "build/$file" "$LIB_HOME/$file"
done
put 755 build/yobu "$HOME/.local/bin/yobu"
put 644 systemd/yobu.service "$UNIT_DIR/yobu.service"
put 644 systemd/yobu-ui.service "$UNIT_DIR/yobu-ui.service"
put 644 assets/yobu.desktop "$DATA_HOME/applications/yobu.desktop"
put 644 assets/yobu.svg "$DATA_HOME/icons/hicolor/scalable/apps/yobu.svg"
put 644 assets/yobu-tray.svg "$DATA_HOME/icons/hicolor/scalable/apps/yobu-tray.svg"
# GTK looks at this folder's time to see whether its list of icons is out of date.
touch "$DATA_HOME/icons/hicolor"

mkdir -p "$CONFIG_HOME/yobu" "$DATA_HOME/yobu" "$STATE_HOME/yobu"
chmod 700 "$CONFIG_HOME/yobu" "$DATA_HOME/yobu" "$STATE_HOME/yobu"
if [ ! -e "$CONFIG_FILE" ]; then
    install -m 600 "$PROJECT_ROOT/config.default.toml" "$CONFIG_FILE"
else
    printf 'Preserved existing %s\n' "$CONFIG_FILE"
fi

set -- "$LIVE_HYPR"
[ ! -f "$TRACKED_HYPR" ] || set -- "$@" "$TRACKED_HYPR"
python3 "$PROJECT_ROOT/scripts/integrate-hyprland.py" install "$@"
set --
[ ! -f "$LIVE_VARS" ] || set -- "$@" "$LIVE_VARS"
[ ! -f "$TRACKED_VARS" ] || set -- "$@" "$TRACKED_VARS"
[ $# -eq 0 ] || python3 "$PROJECT_ROOT/scripts/integrate-hypr-vars.py" install "$@"
python3 "$PROJECT_ROOT/scripts/disable-caelestia-clipboard.py" disable
pkill -f '^wl-paste --type (text|image) --watch cliphist store$' 2>/dev/null || true

systemctl --user daemon-reload
systemctl --user enable yobu.service
systemctl --user restart yobu.service
hyprctl reload >/dev/null || printf 'Hyprland did not answer: reload it to get the shortcut.\n' >&2

printf '\nYobu installed. Press Super+Shift+V to open Clipboard.\n'
printf 'Legacy cliphist data was preserved.\n'
