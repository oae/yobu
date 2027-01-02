#!/bin/sh
# Installs the newest release of Yobu on Linux, for this user only:
#   curl -fsSL https://raw.githubusercontent.com/oae/yobu/main/get.sh | sh
# It downloads the archive, compares its checksum and runs the install.sh that is in it. Run it again to get a newer one.
#   … | sh -s -- v0.2.0     that version
#   … | sh -s -- remove     takes Yobu away again; settings and history stay
set -eu

HOME_PAGE=https://github.com/oae/yobu

stop() {
    printf '%s\n' "$*" >&2
    exit 1
}
get() { curl --fail --silent --show-error --location --proto '=https' --retry 2 "$@"; }

# All of it stands in a function, so that a download that breaks off in the middle runs nothing.
main() {
    machine=$(uname -m)
    case $(uname -s) in
        Linux) ;;
        Darwin) stop "On a Mac take Yobu.dmg: $HOME_PAGE/releases" ;;
        *) stop "On Windows take Yobu-Setup.exe: $HOME_PAGE/releases" ;;
    esac
    case $machine in x86_64 | aarch64) ;; *) stop "There is no Yobu for this processor ($machine)." ;; esac
    [ "$(id -u)" != 0 ] || stop "Yobu is installed for one user: run this without sudo."
    wanted=${1:-}
    needed="curl tar gzip sha256sum systemctl python3 hyprctl"
    # Who has left Hyprland may want to remove Yobu, too.
    [ "$wanted" != remove ] || needed=${needed% hyprctl}
    missing=
    for command in $needed; do
        command -v "$command" >/dev/null 2>&1 || missing="$missing $command"
    done
    [ -z "$missing" ] || stop "Yobu needs Hyprland and a few programs. Missing here:$missing"

    case $wanted in
        "" | remove) tag=$(get "$HOME_PAGE/releases.atom" | grep -o '/releases/tag/v[0-9][0-9.]*"' | tr -d '"' | sed 's|.*/||' | sort -Vr | head -n 1) ;;
        v[0-9]*) tag=$wanted ;;
        *) stop "I do not know \"$wanted\": give a version such as v0.2.0, or remove." ;;
    esac
    [ -n "$tag" ] || stop "GitHub did not say which release is the newest one. Please try again in a moment."

    folder=$(mktemp -d)
    trap 'rm -rf "${folder:?}"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM HUP
    name="yobu-linux-$machine"
    printf 'Downloading Yobu %s …\n' "${tag#v}"
    for file in "$name.tar.gz" "$name.tar.gz.sha256"; do
        get --output "$folder/$file" "$HOME_PAGE/releases/download/$tag/$file" || stop "The download did not work. Nothing was changed."
    done
    (cd "$folder" && sha256sum --check --status "$name.tar.gz.sha256") || stop "The download is damaged. Nothing was changed."
    tar -xzf "$folder/$name.tar.gz" -C "$folder"
    # What it asks is not answered by the rest of this script.
    if [ "$wanted" = remove ]; then "$folder/$name/uninstall.sh" </dev/null; else "$folder/$name/install.sh" </dev/null; fi
}

main "$@"
