# Sourced by the AppImage's launcher before the GTK plugin's hook changes the environment.

# What launcher/xdg-open gives back to the browser.
export WIGGLET_HOST_PATH="$PATH"
export WIGGLET_HOST_XDG_DATA_DIRS="${XDG_DATA_DIRS:-}"
export APPDIR="${APPDIR:-"$(dirname "$(realpath "$0")")"}" # Unset when the AppImage was extracted.
export PATH="$APPDIR/launcher:$PATH"

# The bundled libcurl looks for certificates where Debian keeps them; other distributions differ.
for file in \
    /etc/ssl/certs/ca-certificates.crt \
    /etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem \
    /etc/pki/tls/certs/ca-bundle.crt \
    /etc/ssl/ca-bundle.pem \
    /var/lib/ca-certificates/ca-bundle.pem; do
    if [ -r "$file" ]; then
        export WIGGLET_CA_FILE="$file"
        break
    fi
done
unset file

# Wigglet's windows are always dark; the plugin's hook would pick the light theme on a light desktop.
export APPIMAGE_GTK_THEME="${APPIMAGE_GTK_THEME:-Adwaita:dark}"
