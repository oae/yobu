#!/usr/bin/env bash
# Measures Yobu against the figures in README.md, and new programs against older ones, in turn in the same place.
#   scripts/figures.sh build                    every figure: about 10 minutes
#   scripts/figures.sh build OLD                compared with the programs in the folder OLD too: about 20 minutes
#   scripts/figures.sh build [OLD] --quick      two to five minutes; leaves out what is slow and names it
# The first time with a daemon or lens takes a minute more: each fills two histories with made-up clips, kept in
# build/figures. What does not hold is measured once more.
#
# Other programs that need the processors, the memory or the GPU make everything slower, old and new alike. So what they
# disturbed is done again until they leave it alone, for up to 15 minutes in all, and --quick for up to five. It can run
# beside a build, but then takes longer.
#
# It prints one table and ends with
#   0  every figure holds
#   1  a figure is BROKEN, was NOT MEASURED, or something FAILED
#   2  a figure does not hold, but others were in the way until the end: TOO BUSY, nobody knows, measure it again later
# A figure is BROKEN when it is worse than README.md says or, with OLD, worse than the old programs, by more than the
# noise written beside it in figures/figures.py. The programs are ordinary builds: pictures come from a nested
# compositor, the rest from the control socket and /proc, so no build with measuring lines is needed.
#
# Nothing of this session is touched: a sandbox has its own home, runtime folder, D-Bus, keyring, clipboard, network
# and Hyprland. YOBU_GPU: the GPU it draws on, the first /dev/dri/renderD* by default. Needs bubblewrap, Hyprland,
# foot, dbus, gnome-keyring, libsecret, wl-clipboard, pango, python with PIL, numpy and gi, a C compiler with wlroots,
# wayland-protocols and libdrm, and for the pictures of known text the fonts Cantarell, Liberation, Ubuntu, Roboto,
# DejaVu, Noto and JetBrains Mono Nerd.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
exec python3 -IB "$here/figures/figures.py" "$@"
