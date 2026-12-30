#!/usr/bin/env bash
# Puts Yobu from build/mac/Yobu.dmg on a Mac that has none, starts it as Finder does, and uses it with real keys and a real mouse: it is
# called, searched, pastes into TextEdit, is closed by a click elsewhere and by one on its sign, and starts again with the same history.
#   try-mac.sh [PICTURES]         a folder for pictures of the screen
# For a machine that is thrown away afterwards: it lets Yobu press keys without asking anybody, which only works where the system's own
# list of permissions can be written to, as on GitHub's.
set -euo pipefail
cd "$(dirname "$0")/.."
app=/Applications/Yobu.app at=/Applications/Yobu.app/Contents/MacOS
[[ ! -e $app && ! -e "$HOME/Library/Application Support/Yobu" ]] || { echo "There is a Yobu here already." >&2; exit 1; }
work=$(mktemp -d)
hands="$work/hands"
shots=${1:-$work}
mkdir -p "$shots"

fail() { screencapture -x "$shots/failed.png" || true; echo "$1" >&2; exit 1; }
answers() { for _ in {1..60}; do "$at/yobu" status >/dev/null 2>&1 && return; sleep 0.5; done; fail "Yobu does not answer"; }
finds() { for _ in {1..40}; do [[ $("$at/yobu" query --query "$1") == *'"id":'* ]] && return; sleep 0.25; done; fail "Yobu has not kept: $1"; }
# The sign in the menu bar is a window of Yobu's too, 24 or a little more tall.
is_open() { "$hands" windows Yobu | grep -qE 'size [0-9]+x[0-9]{3}'; }
opens() { for _ in {1..40}; do is_open && { sleep 0.7; return; }; sleep 0.1; done; fail "the shelf does not open: $1"; }
closes() { for _ in {1..40}; do is_open || return 0; sleep 0.1; done; fail "the shelf does not close: $1"; }
call() { "$hands" key 9 cmd shift; } # ⌘⇧V
picture() { screencapture -x "$shots/$1.png"; }

clang -O1 -fobjc-arc -Wall -Werror scripts/e2e/hands.m -framework AppKit -o "$hands"
hdiutil attach -quiet -nobrowse -mountpoint "$work/dmg" build/mac/Yobu.dmg
cp -R "$work/dmg/Yobu.app" /Applications/
hdiutil detach -quiet "$work/dmg"
sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES ('kTCCServiceAccessibility', 'io.github.oae.yobu', 0, 2, 4, 1, 0, 'UNUSED', 0)"
: >"$work/page.txt"
open -a TextEdit "$work/page.txt"
sleep 4

open "$app"
answers
opens "at its first start"
picture first
"$hands" key 53 # Esc
closes "with Esc"
said=$("$at/yobu" doctor)
echo "$said"
[[ $said =~ storage\ +SQLCipher && $said =~ sealed\ plugins\ +yes ]]

for clip in 'otters in the harbour' 'https://example.org/made-up' 'fn main() { println!("made up"); }' 'lilies on the pond'; do
  printf '%s' "$clip" | pbcopy
  finds "${clip%%\"*}"
done
call
opens "with its keys"
picture clips
"$hands" type otters
sleep 1
picture search
"$hands" key 36 # Enter
closes "after a paste"
sleep 1
page=$(osascript -e 'tell application "System Events" to tell process "TextEdit" to get value of text area 1 of scroll area 1 of window 1')
[[ $page == 'otters in the harbour' ]] || fail "what was pasted is: $page"

call
opens "with its keys"
"$hands" click 300 300
closes "with a click elsewhere"
sleep 1 # One on the sign right after it would count as the same click.
read -r x y w h < <("$hands" windows Yobu | sed -E 's/.* at ([0-9]+),([0-9]+) size ([0-9]+)x([0-9]+).*/\1 \2 \3 \4/')
sign=("$((x + w / 2))" "$((y + h / 2))")
"$hands" click "${sign[@]}"
opens "with its sign"
"$hands" click "${sign[@]}"
sleep 1
closes "with its sign"
"$at/yobu" settings
sleep 2
picture settings
is_open || fail "the settings do not open"
"$hands" key 13 cmd # W
closes "its settings, with ⌘W"

# Ended and started again: the history and its key stay.
"$at/yobu-shelf" install
answers
finds 'otters in the harbour'
crashed=$(find "$HOME/Library/Logs/DiagnosticReports" -name 'yobu*' 2>/dev/null || true)
[[ -z $crashed ]] || fail "crashed: $crashed"
echo "Yobu runs, pastes, and has kept what was copied"
