# Installation and rollback

`./install.sh` builds Yobu, installs symlinks owned by this checkout, creates a
user config if absent, enables the graphical-session service, disables the
Caelestia clipboard component, and inserts a marked Hyprland keybinding.

The release build embeds the Magika, PP-OCRv5 Mobile, and YOLOX-Nano models and
statically links ONNX Runtime, so installed systems do not need Python, model
downloads, or `libonnxruntime`.
Tagged release archives are built natively for x86-64 GNU/Linux and ARM64
GNU/Linux and include the Quickshell app, language icons, and license notices.
The pinned prebuilt ONNX Runtime currently makes the x86-64 archive require an
x86-64-v3 CPU; older x86-64 systems should build against a compatible custom
ONNX Runtime instead.

`./uninstall.sh` removes only paths and marked blocks owned by Yobu. It does not
delete `~/.local/share/yobu/yobu.db`, its Secret Service key, or cliphist data.
Pass `--purge` only when you intentionally want Yobu's local database removed;
the keyring entry must still be removed manually from the system secrets UI.

The live desktop override and Archer snapshot are both managed. If either file
contains unrelated uncommitted customization, the integration helper preserves
it and only replaces the `-- yobu:begin`/`-- yobu:end` block.
