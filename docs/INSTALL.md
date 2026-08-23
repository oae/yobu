# Installation and rollback

`./install.sh` builds Yobu, installs symlinks owned by this checkout, creates a
user config if absent, enables the graphical-session service, disables the
Caelestia clipboard component, and inserts a marked Hyprland keybinding.

`./uninstall.sh` removes only paths and marked blocks owned by Yobu. It does not
delete `~/.local/share/yobu/yobu.db`, its Secret Service key, or cliphist data.
Pass `--purge` only when you intentionally want Yobu's local database removed;
the keyring entry must still be removed manually from the system secrets UI.

The live desktop override and Archer snapshot are both managed. If either file
contains unrelated uncommitted customization, the integration helper preserves
it and only replaces the `-- yobu:begin`/`-- yobu:end` block.

