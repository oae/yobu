#!/usr/bin/env bash
# Runs the tests of the plugins in plugins/ that `blood test` leaves out. Each of them is a package with the name of the kit's, as those of
# other people are, so only one could be in the workspace. Here each gets a folder of its own.
set -euo pipefail

cd "$(dirname -- "${BASH_SOURCE[0]}")/.."
command -v blood >/dev/null || export PATH="$HOME/.blood/bin:$PATH"
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
for plugin in plugins/*; do
  grep -q "\"$plugin\"" workspace.blood && continue
  cp -r "$plugin" "$work/one"
  echo "$plugin"
  # Blood wants a repository.
  (cd "$work/one" && git init -q && blood test --timeout=20)
  rm -rf -- "${work:?}/one"
done
