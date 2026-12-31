#!/bin/bash
# Creates a self-signed certificate to sign the macOS application with, for want of an Apple
# Developer ID. macOS remembers permissions by an application's signature: with the same
# certificate in every release the permission to move the pointer survives updates, which it does
# not with the ad-hoc signature. The warning at the first launch stays; only Apple's own
# certificates (and notarization) remove that.
#
#   tools/create-signing-certificate.sh [directory]
#
# Run it once and keep both files: whoever has them can sign as Wigglet, and a new certificate
# makes every user give the permission again.
set -euo pipefail
OUT="${1:-$HOME/.wigglet-signing}"
if [ -e "$OUT/certificate.p12" ]; then
    echo "Error: $OUT/certificate.p12 exists already" >&2
    exit 1
fi
umask 077
mkdir -p "$OUT"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/request.cnf" << 'EOF'
[req]
distinguished_name = name
x509_extensions = extensions
prompt = no
[name]
CN = Wigglet Self-Signed
[extensions]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
# The system's openssl: `security` cannot read what newer ones write by default.
/usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 7300 -config "$WORK/request.cnf" \
    -keyout "$WORK/key.pem" -out "$WORK/certificate.pem" 2> /dev/null
/usr/bin/openssl rand -hex 24 > "$OUT/password"
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/certificate.pem" \
    -name "Wigglet Self-Signed" -passout "file:$OUT/password" -out "$OUT/certificate.p12"

cat << EOF
Created $OUT/certificate.p12 and $OUT/password. Keep a copy of both somewhere safe.

To sign releases on GitHub, store them as secrets of the repository:
  base64 -i "$OUT/certificate.p12" | gh secret set MACOS_CERTIFICATE
  gh secret set MACOS_CERTIFICATE_PASSWORD < "$OUT/password"

To sign a local build:
  WIGGLET_SIGN_P12="$OUT/certificate.p12" WIGGLET_SIGN_PASSWORD="\$(cat "$OUT/password")" ./build-macos-app.sh
EOF
