#!/usr/bin/env bash
# Measures Yobu against the figures in README.md, and new programs against older ones, in turn in the same place.
#   scripts/figures.sh build                    every figure: about 5 minutes
#   scripts/figures.sh build OLD                compared with the programs in the folder OLD too: about 8 minutes
#   scripts/figures.sh build [OLD] --quick      about a minute, a minute and a half with OLD; leaves out what is slow and names it
# The first time with a daemon or lens takes a minute more: each fills two histories with made-up clips, kept in
# build/figures. What does not hold, or was disturbed by other programs, is measured again, which takes longer; it
# waits up to 15 minutes (--quick: one) for a machine that has no processor to spare.
#
# It prints one table and ends with 0 only when every figure holds. A figure is BROKEN when it is worse than README.md
# says or, with OLD, worse than the old programs, by more than the noise written beside it in figures/figures.py. What
# could not be measured has not passed. The programs are ordinary builds: pictures come from a nested compositor, the
# rest from the control socket and /proc, so no build with measuring lines is needed.
#
# Nothing of this session is touched: a sandbox has its own home, runtime folder, D-Bus, keyring, clipboard, network
# and Hyprland. YOBU_GPU: the GPU it draws on, the first /dev/dri/renderD* by default. Needs bubblewrap, Hyprland,
# foot, dbus, gnome-keyring, libsecret, wl-clipboard, pango, python with PIL, numpy and gi, a C compiler with wlroots
# and wayland-protocols, and for the pictures of known text the fonts Cantarell, Liberation, Ubuntu, Roboto, DejaVu,
# Noto and JetBrains Mono Nerd.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
exec python3 -IB "$here/figures/figures.py" "$@"
