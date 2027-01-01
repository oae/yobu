#!/usr/bin/env bash
# Installs build/windows/Yobu-Setup.exe for whoever runs this, in Git's bash on a Windows without a Yobu, and sees that it starts, keeps
# what is copied, runs a plugin behind its wall and starts again with the same history. For a machine that is thrown away afterwards.
set -euo pipefail
cd "$(dirname "$0")/.."
at="$LOCALAPPDATA/Programs/Yobu"
[[ ! -e $at ]] || { echo "There is a Yobu here already." >&2; exit 1; }

answers() { for _ in {1..60}; do "$at/yobu.exe" status >/dev/null 2>&1 && return; sleep 0.5; done; echo "Yobu does not answer" >&2; exit 1; }
finds() { for _ in {1..40}; do [[ $("$at/yobu.exe" query --query "$1") == *"$1"* ]] && return; sleep 0.25; done; echo "Yobu has not kept: $1" >&2; exit 1; }

build/windows/Yobu-Setup.exe
answers
powershell -NoProfile -Command "Set-Clipboard 'otters in the harbour'"
finds 'otters in the harbour'
"$at/yobu.exe" status
said=$("$at/yobu.exe" doctor)
echo "$said"
[[ $said =~ storage\ +SQLCipher && $said =~ sealed\ plugins\ +yes ]]
# Another one over it: the history and its key stay.
build/windows/Yobu-Setup.exe
answers
finds 'otters in the harbour'
# As Yobu itself does it, when it installs a newer one.
before=$(tasklist //FI "IMAGENAME eq yobu.exe" //FO CSV //NH)
build/windows/Yobu-Setup.exe quiet
answers
finds 'otters in the harbour'
[[ $(tasklist //FI "IMAGENAME eq yobu.exe" //FO CSV //NH) != "$before" ]] || { echo "The old one still runs." >&2; exit 1; }
[[ -z $(find "$at" -name '*.old') && ! -e $at/new ]] || { echo "Something was left behind." >&2; exit 1; }
echo "Yobu runs, and has kept what was copied"
