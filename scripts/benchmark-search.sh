#!/bin/sh
set -eu

runs=${1:-50}
i=0
total=0
while [ "$i" -lt "$runs" ]; do
    started=$(date +%s%N)
    yobu query --provider clipboard --query test --limit 80 >/dev/null
    ended=$(date +%s%N)
    total=$((total + ended - started))
    i=$((i + 1))
done
printf 'mean end-to-end query: %s ms (%s runs)\n' "$((total / runs / 1000000))" "$runs"

