# Sourced by the AppImage's launcher before the GTK plugin's hook changes the environment.

# What launcher/ gives back to the programs of the host.
export WIGGLET_HOST_PATH="$PATH"
export WIGGLET_HOST_XDG_DATA_DIRS="${XDG_DATA_DIRS:-}"
export APPDIR="${APPDIR:-"$(dirname "$(realpath "$0")")"}" # Unset when the AppImage was extracted.
export PATH="$APPDIR/launcher:$PATH"
