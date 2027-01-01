#!/bin/sh
# Installs Yobu for this user, and builds it first unless this is a release archive, which has the programs in it.
# Safe to run again, and it replaces the older Rust and Quickshell version. Settings, history and the database key
# are never touched.
#   install.sh update DIR   for Yobu itself, when it installs a release: keeps what was there in DIR, and restarts nothing
#   install.sh back DIR     puts that back
#   install.sh done DIR     the new version works. Until this is said, a unit puts the old one back when the person signs in, so that a power cut
#                           leaves no mixture of both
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
PLAIN_HYPR="$CONFIG_HOME/yobu/hyprland.lua"
TRACKED_VARS="$HOME/code/homelab/archer/configs/home/alperen/.config/caelestia/hypr-vars.lua"

MEND_UNIT="$UNIT_DIR/yobu-mend.service"
mended() { rm -f "$MEND_UNIT" "$UNIT_DIR/graphical-session.target.wants/yobu-mend.service" "$KEPT/whole"; }

# A release archive has no sources.
[ -d "$PROJECT_ROOT/pkg" ] && tools="git clang ld.lld cmake ninja g++" || tools=
mode=${1:-}
KEPT=${2:-}
case $mode in
    "") tools="$tools hyprctl python3" ;;
    update | back | done) [ -n "$KEPT" ] && [ ! -d "$PROJECT_ROOT/pkg" ] || exit 2 ;;
    *) exit 2 ;;
esac
if [ "$mode" = done ]; then
    mended
    systemctl --user daemon-reload
    exit
fi
[ "$mode" != back ] || PROJECT_ROOT=$KEPT
for command in $tools curl systemctl; do
    command -v "$command" >/dev/null 2>&1 || {
        printf 'Missing required command: %s\n' "$command" >&2
        exit 1
    }
done

[ ! -d "$PROJECT_ROOT/pkg" ] || "$PROJECT_ROOT/scripts/build.sh"

# Nothing is replaced by programs that cannot start here.
missing=$(ldd "$PROJECT_ROOT"/build/yobu "$PROJECT_ROOT"/build/yobu-shelf "$PROJECT_ROOT"/build/yobu-lens "$PROJECT_ROOT"/build/yobu-link 2>&1 | grep 'not found' | sort -u || true)
if [ -n "$missing" ] || ! "$PROJECT_ROOT/build/yobu" --version >/dev/null; then
    printf 'These programs cannot run on this machine.\n%s\n' "$missing" >&2
    exit 1
fi

# put MODE SOURCE TARGET. First every file is written beside the old one, then all of them are renamed: nobody ever sees half a
# file, an old symlink is replaced and not followed, and a full disk or Ctrl+C leaves the version that was there as it was.
put() {
    case $step in
        keep)
            [ -e "$3" ] || return 0
            mkdir -p "$(dirname "$KEPT/$2")"
            cp -pL "$3" "$KEPT/$2"
            sync "$KEPT/$2"
            ;;
        write)
            [ "$mode" != back ] || [ -e "$PROJECT_ROOT/$2" ] || return 0
            mkdir -p "$(dirname "$3")"
            install -m "$1" "$PROJECT_ROOT/$2" "$3.new"
            # What a name stands for is on the disk before the name is.
            sync "$3.new"
            ;;
        rename) [ ! -e "$3.new" ] || mv -fT "$3.new" "$3" ;;
        undo) rm -f "$3.new" ;;
    esac
}
put_all() {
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
    put 644 assets/yobu.desktop "$DATA_HOME/applications/yobu.desktop"
    put 644 assets/yobu.svg "$DATA_HOME/icons/hicolor/scalable/apps/yobu.svg"
    put 644 assets/yobu-tray.svg "$DATA_HOME/icons/hicolor/scalable/apps/yobu-tray.svg"
}
if [ "$mode" = update ]; then
    step=keep
    put_all
    # Plugins of Yobu's own that the new version does not have any more.
    (cd "$LIB_HOME" && find plugins -type f) | while read -r file; do
        [ -e "$KEPT/build/$file" ] || { install -D -m 644 "$LIB_HOME/$file" "$KEPT/build/$file" && sync "$KEPT/build/$file"; }
    done
    : >"$KEPT/whole"
    quoted() { printf '"%s"' "$(printf %s "$1" | sed 's/[\\"]/\\&/g; s/%/%%/g; s/\$/$$/g')"; }
    mkdir -p "$UNIT_DIR/graphical-session.target.wants"
    {
        printf '[Unit]\nDescription=Yobu goes back to the version before an update that was interrupted\n'
        printf 'ConditionPathExists=%s\n' "$(printf %s "$KEPT/whole" | sed 's/%/%%/g')"
        printf 'PartOf=graphical-session.target\nAfter=graphical-session.target\nBefore=yobu.service\n\n[Service]\nType=oneshot\n'
        printf 'ExecStart=/bin/sh %s back %s\n' "$(quoted "$PROJECT_ROOT/install.sh")" "$(quoted "$KEPT")"
    } >"$MEND_UNIT"
    ln -sf ../yobu-mend.service "$UNIT_DIR/graphical-session.target.wants/yobu-mend.service"
    # This script, too: after a power cut an empty one would say that all went well.
    sync "$PROJECT_ROOT/install.sh" "$PROJECT_ROOT" "$KEPT" "$MEND_UNIT" "$UNIT_DIR" "$UNIT_DIR/graphical-session.target.wants"
fi
# Nothing has been replaced then, so there is nothing to put back either.
trap 'step=undo; put_all; [ "$mode" != update ] || mended; printf "Nothing was installed.\n" >&2' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
step=write
put_all
trap - EXIT
# Only names change from here on, so it goes to the end.
trap '' INT TERM HUP
step=rename
put_all
sync "$LIB_HOME" "$HOME/.local/bin" "$UNIT_DIR"
trap - INT TERM HUP

if [ "$mode" = back ]; then
    mended
    systemctl --user daemon-reload
    exit
fi

# A person who installs Yobu by hand does not want an older one back at the next sign-in.
[ -n "$mode" ] || { KEPT="$STATE_HOME/yobu/update/old"; mended; }

# Older versions had a unit for the shelf. The daemon starts it without one now, with a channel that nobody else gets.
systemctl --user disable --now yobu-ui.service 2>/dev/null || true
rm -f "$UNIT_DIR/yobu-ui.service"
if [ -L "$CONFIG_HOME/quickshell/yobu" ]; then
    rm "$CONFIG_HOME/quickshell/yobu"
elif [ -e "$CONFIG_HOME/quickshell/yobu" ]; then
    printf 'Left alone, no longer used: %s\n' "$CONFIG_HOME/quickshell/yobu"
fi

# GTK looks at this folder's time to see whether its list of icons is out of date.
touch "$DATA_HOME/icons/hicolor"

mkdir -p "$CONFIG_HOME/yobu" "$DATA_HOME/yobu" "$STATE_HOME/yobu"
chmod 700 "$CONFIG_HOME/yobu" "$DATA_HOME/yobu" "$STATE_HOME/yobu"
if [ ! -e "$CONFIG_FILE" ]; then
    install -m 600 "$PROJECT_ROOT/config.default.toml" "$CONFIG_FILE"
else
    printf 'Preserved existing %s\n' "$CONFIG_FILE"
    # Settings that this version does not have go with the next change. An older one that is put back would miss them.
    if [ ! -e "$CONFIG_FILE.before-plugins" ] && ! grep -q '^\[clipboard\]' "$CONFIG_FILE"; then
        install -m 600 "$CONFIG_FILE" "$CONFIG_FILE.before-plugins"
        printf 'Kept a copy of it for the way back: %s\n' "$CONFIG_FILE.before-plugins"
    fi
fi

if [ -n "$mode" ]; then
    # Whoever has Yobu in their settings of Hyprland gets what is new there. Nobody else is added to, and nothing of theirs is switched off.
    set --
    for file in "$LIVE_HYPR" "$TRACKED_HYPR"; do
        if [ -f "$file" ] && grep -q 'BEGIN yobu (managed)' "$file"; then set -- "$@" "$file"; fi
    done
    if command -v python3 >/dev/null 2>&1; then
        [ $# -eq 0 ] || python3 "$PROJECT_ROOT/scripts/integrate-hyprland.py" install "$@"
        [ ! -f "$PLAIN_HYPR" ] || python3 "$PROJECT_ROOT/scripts/integrate-hyprland.py" plain "$PLAIN_HYPR"
    fi
    systemctl --user daemon-reload
    exit
fi

if [ -d "$CONFIG_HOME/caelestia" ]; then
    set -- "$LIVE_HYPR"
    [ ! -f "$TRACKED_HYPR" ] || set -- "$@" "$TRACKED_HYPR"
    python3 "$PROJECT_ROOT/scripts/integrate-hyprland.py" install "$@"
    set --
    [ ! -f "$LIVE_VARS" ] || set -- "$@" "$LIVE_VARS"
    [ ! -f "$TRACKED_VARS" ] || set -- "$@" "$TRACKED_VARS"
    [ $# -eq 0 ] || python3 "$PROJECT_ROOT/scripts/integrate-hypr-vars.py" install "$@"
    python3 "$PROJECT_ROOT/scripts/disable-caelestia-clipboard.py" disable
    pkill -f '^wl-paste --type (text|image) --watch cliphist store$' 2>/dev/null || true
else
    # Without Caelestia nobody knows which file is Hyprland's own: Yobu writes one in its folder, and says how to load it.
    python3 "$PROJECT_ROOT/scripts/integrate-hyprland.py" plain "$PLAIN_HYPR"
fi

systemctl --user daemon-reload
systemctl --user enable yobu.service
systemctl --user restart yobu.service
hyprctl reload >/dev/null || printf 'Hyprland did not answer: reload it to get the shortcut.\n' >&2

keys=$(head -n 1 "$STATE_HOME/yobu/shortcut" 2>/dev/null || true)
keys=${keys:-Super+Shift+V}
if [ -d "$CONFIG_HOME/caelestia" ] || grep -rqs yobu "$CONFIG_HOME/hypr"; then
    printf '\nYobu is installed. %s opens it.\n' "$keys"
else
    printf '\nYobu is installed. One step is left: Hyprland has to know its shortcut.\n'
    printf 'In ~/.config/hypr/hyprland.lua add this line:\n\n    pcall(dofile, "%s")\n\n' "$PLAIN_HYPR"
    printf 'or, if yours is hyprland.conf, this one:\n\n    bind = SUPER SHIFT, V, global, yobu:toggle\n\n'
    printf 'Then %s opens Yobu. Until then `yobu toggle` does.\n' "$keys"
fi
